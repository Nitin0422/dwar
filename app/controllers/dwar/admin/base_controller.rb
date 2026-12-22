# frozen_string_literal: true

module Dwar
  module Admin
    # Base controller for the admin namespace. All admin controllers
    # inherit from this and enforce the authorization hook (FR-10:
    # fail closed — no hook configured means every request is denied).
    #
    # The parent class comes from config.parent_controller, so hosts can bring
    # in their own current_user. CSRF protection is declared here so that it
    # never depends on that parent.
    class BaseController < Dwar.config.parent_controller.to_s.constantize
      layout "dwar"
      protect_from_forgery with: :exception
      before_action :authorize_admin!

      private

      # Evaluate the host-configured authorization hook.
      # - No hook (nil) or non-callable -> 403 fail-closed ("not configured").
      # - Hook returns truthy -> proceed.
      # - Hook returns falsy -> 403 fail-closed ("access denied", distinct
      #   from the unconfigured message).
      # - Hook raises -> propagate as 500 (fail-loud, do not rescue).
      def authorize_admin!
        hook = Dwar.config.authorization

        unless hook.respond_to?(:call)
          render plain: "Dwar admin is disabled: no authorization hook configured", status: :forbidden
          return
        end

        result = hook.call(self)

        unless result
          render plain: "Dwar admin access denied: the authorization hook returned a falsy value", status: :forbidden
          return # rubocop:disable Style/RedundantReturn -- necessary in Rails before_action to halt action execution
        end
      end
    end
  end
end
