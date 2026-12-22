# frozen_string_literal: true

require "test_helper"
require "open3"

class AuthorizationTest < ActionDispatch::IntegrationTest
  def setup
    Dwar.reset_config
  end

  def teardown
    Dwar.reset_config
  end

  # AC: With no authorization hook configured, every admin route
  # denies access (fail closed) — 403 + clear deny message. Memberships are
  # nested under their group; auth runs before the group lookup, so no
  # group fixture is needed for the deny path.
  ["/dwar", "/dwar/admin/flags", "/dwar/admin/groups", "/dwar/admin/groups/1/memberships", "/dwar/admin/users"].each do |path|
    test "no hook configured: #{path} denies access with 403" do
      get path

      assert_response :forbidden
      assert_includes response.body, "Dwar admin is disabled"
      assert_includes response.body, "no authorization hook configured"
    end
  end

  # A literal non-callable value is treated the same as no hook: it cannot
  # authorize, so the "not configured" message is correct.
  test "non-callable authorization value uses the not-configured message" do
    Dwar.configure { |c| c.authorization = true }

    get "/dwar/admin/flags"

    assert_response :forbidden
    assert_includes response.body, "no authorization hook configured"
    refute_includes response.body, "access denied"
  end

  # AC: With a hook configured to return false, every admin route
  # denies access (fail closed).
  test "hook returning false denies all admin paths with 403" do
    Dwar.configure { |c| c.authorization = ->(_controller) { false } }

    ["/dwar", "/dwar/admin/flags", "/dwar/admin/groups", "/dwar/admin/groups/1/memberships", "/dwar/admin/users"].each do |path|
      get path

      assert_response :forbidden
      assert_includes response.body, "access denied"
      refute_includes response.body, "no authorization hook configured"
    end
  end

  # AC: nil and false are distinct failure modes: the unconfigured message
  # must never be shown for a configured hook that denied access.
  test "nil and false authorization hooks produce distinct deny messages" do
    get "/dwar/admin/flags"
    nil_body = response.body

    Dwar.configure { |c| c.authorization = ->(_controller) { false } }
    get "/dwar/admin/flags"
    false_body = response.body

    assert_response :forbidden
    assert_includes nil_body, "no authorization hook configured"
    assert_includes false_body, "access denied"
    refute_equal nil_body, false_body
  end

  # AC: a hook failure is a server error, not a silent deny. The controller
  # deliberately does not rescue hook exceptions (fail loud). The test env
  # uses show_exceptions = :rescuable, which re-raises unrescuable errors, so
  # assert_raises observes the propagated exception rather than a 500 body.
  test "hook raising an exception propagates instead of denying with 403" do
    error = Class.new(StandardError)
    Dwar.configure do |c|
      c.authorization = ->(_controller) { raise error, "auth backend exploded" }
    end

    raised = assert_raises(error) { get "/dwar/admin/flags" }

    assert_equal "auth backend exploded", raised.message
  end

  # AC: With a hook configured to return true, admin routes are
  # reachable (200).
  test "hook returning true allows access to admin flags index" do
    Dwar.configure { |c| c.authorization = ->(_controller) { true } }

    get "/dwar/admin/flags"

    assert_response :success
  end

  # AC: The hook receives the controller as context and the caller
  # can inspect controller.params/request.
  test "hook receives controller as context" do
    captured = nil

    Dwar.configure do |c|
      c.authorization = ->(controller) {
        captured = controller
        true
      }
    end

    get "/dwar/admin/flags"

    assert_kind_of ActionController::Base, captured
    assert_respond_to captured, :params
    assert_respond_to captured, :request
    assert captured.params.is_a?(ActionController::Parameters)
    assert captured.request.is_a?(ActionDispatch::Request)
  end

  # The parent is read when the class loads, so this needs its own process.
  test "admin controllers inherit from the configured parent controller" do
    script = <<~RUBY
      require "./test/dummy/config/environment"
      puts Dwar::Configuration.new.parent_controller
      Dwar.configure { |c| c.parent_controller = "ApplicationController" }
      puts Dwar::Admin::BaseController.superclass
    RUBY
    env = {"RAILS_ENV" => "test", "CI" => nil}
    output, status = Open3.capture2e(env, RbConfig.ruby, "-e", script, chdir: File.expand_path("../../../..", __dir__))

    assert status.success?, output
    assert_equal %w[ActionController::Base ApplicationController], output.lines.last(2).map(&:strip)
  end

  test "inline scripts and styles carry the host CSP nonce" do
    Dwar.configure { |c| c.authorization = ->(_controller) { true } }
    group = Dwar::Group.create!(name: "csp_group")

    csp = {
      "action_dispatch.content_security_policy" => ActionDispatch::ContentSecurityPolicy.new { |policy| policy.script_src :self },
      "action_dispatch.content_security_policy_nonce_generator" => ->(_request) { "abc123" }
    }

    original = Rails.application.env_config.slice(*csp.keys)
    Rails.application.env_config.merge!(csp)
    get "/dwar/admin/groups/#{group.id}/memberships"

    tags = response.body.scan(/<(?:script|style)\b[^>]*>$/)
    assert_equal 4, tags.size
    assert tags.all? { |tag| tag.include?('nonce="abc123"') }, tags.inspect
  ensure
    Rails.application.env_config.merge!(original) if original
  end
end
