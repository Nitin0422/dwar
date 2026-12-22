# frozen_string_literal: true

module Dwar
  # Public evaluation API implementing FR-3 resolution.
  #
  # Returns +true+ or +false+ for whether a flag is enabled for an actor,
  # never raising because of its inputs. Database errors do raise: treating
  # them as "off" would silently disable features. Delegates all percentage
  # math to Dwar::Bucketing; no hash or bucket logic is duplicated here.
  #
  # Results are cached per request or job via Dwar::Cache while Dwar.config.cache is
  # truthy (the default). Committed writes invalidate through model
  # after_commit hooks; with caching disabled every call re-evaluates.
  module Evaluator
    class << self
      # Returns +true+ or +false+ for whether the flag identified by
      # +flag_key+ is enabled for +actor+. +actor+ is optional and may
      # be omitted for non-percentage checks.
      #
      # With caching enabled the result is served from Dwar::Cache keyed by
      # [flag key, actor type, actor id, generation, flag version]; with
      # caching disabled the flag is resolved on every call.
      def enabled?(flag_key, actor = nil)
        return evaluate_fresh(flag_key, actor) unless Dwar.config.cache

        Dwar::Cache.fetch(flag_key, actor) { evaluate_fresh(flag_key, actor) }
      end

      private

      # Skips the ActiveRecord query cache. It lasts as long as the request or
      # job, so it would hide flag changes from long-running work.
      def evaluate_fresh(flag_key, actor)
        Dwar::ApplicationRecord.uncached { evaluate(flag_key, actor) }
      end

      # Core FR-3 resolution (uncached).
      #
      # Resolution order:
      # 1. Unknown flag key -> +false+ (never raises).
      # 2. Flag disabled -> +false+.
      # 3. Flag fully enabled -> +true+.
      # 4. Percentage-only -> +true+ iff actor supplied with a stable id
      #    AND +Bucketing.bucket(actor) < percentage+; no actor -> +false+.
      # 5. Group-targeted -> actor must belong to a targeted group AND,
      #    when a percentage is set, +Bucketing.bucket(actor) < percentage+.
      def evaluate(flag_key, actor)
        flag = Dwar::Flag.find_by(key: flag_key.to_s)
        return false unless flag

        if flag.disabled?
          false
        elsif flag.enabled?
          true
        elsif flag.percentage?
          return false unless actor
          bucket = safe_bucket(flag, actor)
          return false unless bucket
          bucket < flag.percentage
        elsif flag.groups?
          return false unless actor
          belongs_to_targeted_group?(actor, flag)
        elsif flag.groups_and_percentage?
          return false unless actor
          return false unless belongs_to_targeted_group?(actor, flag)
          bucket = safe_bucket(flag, actor)
          return false unless bucket
          bucket < flag.percentage
        else
          false
        end
      end

      # Returns the bucket for the actor, or +nil+ when it has no usable id.
      def safe_bucket(flag, actor)
        type = Dwar::Actor.type_of(actor)
        id = Dwar::Actor.id_of(actor)
        return nil unless type && id

        Dwar::Bucketing.bucket(flag.key, type, id)
      end

      # Returns +true+ if +actor+ belongs to any targeted group of the flag.
      # An actor without a usable id yields +false+.
      #
      # The id is bound as a String because the column is varchar: on
      # PostgreSQL an integer bind could force a cast and raise on UUIDs.
      def belongs_to_targeted_group?(actor, flag)
        type = Dwar::Actor.type_of(actor)
        id = Dwar::Actor.id_of(actor)
        return false unless type && id

        Dwar::GroupMembership.where(actor_type: type, actor_id: id)
          .where(group_id: flag.group_ids)
          .exists?
      end
    end
  end
end
