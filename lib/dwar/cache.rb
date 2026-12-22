# frozen_string_literal: true

module Dwar
  # Read-through cache for flag evaluation results, scoped to one unit of work
  # (a web request or a background job).
  #
  # Dwar::Engine opens a scope when the Rails executor starts a unit of work
  # and closes it when the work completes, so a flag change made in any process
  # is seen by the next request or job everywhere. Without an open scope
  # nothing is cached and every call evaluates.
  #
  # Two limits protect long-running work: a scope drops its entries once they
  # are MAX_AGE seconds old, and when it reaches MAX_ENTRIES.
  #
  # Entries are keyed by [flag key, actor type, actor id, global generation,
  # flag version]. Writes in this process bump the generation, which
  # invalidates every open scope at once, so the next evaluation after a
  # committed write recomputes. Per-flag versions add granularity for future
  # selective invalidation.
  #
  # Caveat: invalidation fires from ActiveRecord after_commit hooks, so writes
  # that bypass callbacks (update_column, update_all, delete_all, raw SQL)
  # leave stale entries behind until the scope ends or reaches MAX_AGE.
  #
  # All state is guarded by a single Mutex, and the lock is never held while
  # the fetch block runs (the block hits the database), so concurrent readers
  # cannot deadlock. A computation that races with an invalidation is
  # discarded instead of stored.
  #
  # The counters and reset! below are internal test instrumentation,
  # not public API (same standing as Dwar.reset_config). reset! replaces the
  # lock object itself and is therefore not thread-safe: call it only when no
  # other thread is evaluating.
  module Cache
    # Sentinel distinguishing a cached +false+ from a cache miss.
    CACHE_MISS = Object.new
    private_constant :CACHE_MISS

    # Longest time, in seconds, that a result may be reused within one scope.
    MAX_AGE = 10

    # Most results one scope may hold before it starts over.
    MAX_ENTRIES = 1_000

    SCOPE_KEY = :dwar_cache_scope
    private_constant :SCOPE_KEY

    Scope = Struct.new(:entries, :started_at)
    private_constant :Scope

    class << self
      # Opens an empty scope for the current unit of work.
      def start_scope
        ActiveSupport::IsolatedExecutionState[SCOPE_KEY] = Scope.new({}, now)
      end

      # Closes the current scope; evaluations are uncached until the next one.
      def end_scope
        ActiveSupport::IsolatedExecutionState.delete(SCOPE_KEY)
      end

      # Read-through fetch: returns the cached boolean for +flag_key+ and
      # +actor+, or yields to compute it, stores the result and returns it.
      # The key is normalized defensively so the evaluator's never-raise
      # contract holds with caching on.
      def fetch(flag_key, actor = nil)
        scope = ActiveSupport::IsolatedExecutionState[SCOPE_KEY]
        return yield unless scope

        key = flag_key.to_s
        actor_type, actor_id = normalize_actor(actor)
        generation, version = snapshot(key)
        cache_key = [key, actor_type, actor_id, generation, version]

        cached = mutex.synchronize do
          expire(scope)
          if scope.entries.key?(cache_key)
            @hits += 1
            scope.entries[cache_key]
          else
            CACHE_MISS
          end
        end
        return cached unless cached.equal?(CACHE_MISS)

        result = yield
        mutex.synchronize do
          @misses += 1
          # A concurrent invalidation moved the versions on while the block
          # ran: discard the stale computation instead of caching it.
          if @generation == generation && (@versions[key] || 0) == version
            scope.entries.clear if scope.entries.size >= MAX_ENTRIES
            scope.entries[cache_key] = result
          end
        end
        result
      end

      # Bumps the versions of +flag_keys+ and the global generation, so every
      # entry in every open scope stops matching.
      # Always bumps the generation, even for an empty key list, so callers
      # that could not resolve keys (e.g. after a cascade destroy) still
      # invalidate.
      def bump_flags(flag_keys)
        keys = Array(flag_keys).compact.map(&:to_s)
        mutex.synchronize do
          keys.each { |k| @versions[k] = (@versions[k] || 0) + 1 }
          @generation += 1
        end
      end

      # Best-effort variant resolving flag keys from ids first; falls back to
      # a global-only bump when the flags are already gone. Never raises, so
      # after_commit hooks cannot break the write that triggered them.
      def bump_flags_by_id(flag_ids)
        bump_flags(resolve_flag_keys(flag_ids))
      end

      # Best-effort variant resolving the keys of flags targeting the given
      # groups; same never-raise, global-always semantics as bump_flags_by_id.
      def bump_flags_for_groups(group_ids)
        bump_flags(resolve_group_flag_keys(group_ids))
      end

      # Internal: number of evaluations served from the cache.
      def hits
        mutex.synchronize { @hits }
      end

      # Internal: number of evaluations computed (and stored when still
      # fresh at store time).
      def misses
        mutex.synchronize { @misses }
      end

      # Internal: current global generation; every committed write bumps it.
      def generation
        mutex.synchronize { @generation }
      end

      # Internal, test-only: full reset for test isolation — current scope,
      # versions, generation and counters. Not thread-safe (replaces the
      # lock); call only when no other thread is evaluating.
      def reset!
        @mutex = Mutex.new
        end_scope
        @versions = {}
        @generation = 0
        @hits = 0
        @misses = 0
        true
      end

      private

      attr_reader :mutex

      # Snapshots the versions a fetch is keyed on. A single lock acquisition
      # keeps generation and flag version consistent with each other.
      def snapshot(key)
        mutex.synchronize { [@generation, @versions[key] || 0] }
      end

      def normalize_actor(actor)
        return ["", ""] if actor.nil?

        [Dwar::Actor.type_of(actor).to_s, Dwar::Actor.id_of(actor).to_s]
      end

      # Call with the mutex held.
      def expire(scope)
        return if now - scope.started_at < MAX_AGE

        scope.entries.clear
        scope.started_at = now
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def resolve_flag_keys(flag_ids)
        ids = Array(flag_ids).compact.uniq
        return [] if ids.empty?

        Dwar::Flag.where(id: ids).pluck(:key)
      rescue
        []
      end

      def resolve_group_flag_keys(group_ids)
        ids = Array(group_ids).compact.uniq
        return [] if ids.empty?

        Dwar::Flag.joins(:flag_groups).where(flag_groups: {group_id: ids}).distinct.pluck(:key)
      rescue
        []
      end
    end

    reset!
  end
end
