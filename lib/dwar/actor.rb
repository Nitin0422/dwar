# frozen_string_literal: true

module Dwar
  # Internal: how an actor (usually a host user record) is identified, shared
  # by evaluation, caching and auditing so they always agree.
  module Actor
    class << self
      # ActiveRecord classes use their polymorphic name, the same value Rails
      # stores in actor_type. For single-table inheritance that is the base
      # class, so a Staff < User record matches a membership stored as "User".
      # Returns nil when the actor has no usable class.
      def type_of(actor)
        klass = actor.class
        klass.respond_to?(:polymorphic_name) ? klass.polymorphic_name : klass.to_s
      rescue
        nil
      end

      # The id as a String, or nil when it is missing, blank or raises.
      def id_of(actor)
        id = actor.id.to_s
        id.empty? ? nil : id
      rescue
        nil
      end
    end
  end
end
