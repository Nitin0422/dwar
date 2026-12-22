# frozen_string_literal: true

require "rails/engine"

module Dwar
  class Engine < ::Rails::Engine
    isolate_namespace Dwar

    # The executor wraps every web request and background job.
    initializer "dwar.cache_scope" do |app|
      app.executor.to_run { Dwar::Cache.start_scope }
      app.executor.to_complete { Dwar::Cache.end_scope }
    end
  end
end
