# frozen_string_literal: true

require 'test_helper'
require 'open3'
require 'tmpdir'

# base_controller_class is read once, when DashboardController loads, so a page
# under a host's controller needs a process of its own to render in.
class HostBaseControllerTest < ActiveSupport::TestCase
  SCRIPT = <<~RUBY
    require 'test_helper'
    Testimonials.config.base_controller_class = 'HostAdminBaseController'
    Testimonials::TestimonialsController

    class HostedDashboardTest < ActionDispatch::IntegrationTest
      test 'every page renders under the host controller' do
        Testimonials.config.authorize_admin = ->(_request) { true }
        testimonial = Testimonials::Testimonial.create!(kind: 'text', body: 'Wonderful tool')
        nps_response = Testimonials::NpsResponse.create!(score: 9)

        ['/testimonials/dashboard/testimonials', "/testimonials/dashboard/testimonials/\#{testimonial.id}",
         '/testimonials/dashboard/nps_responses', "/testimonials/dashboard/nps_responses/\#{nps_response.id}",
         '/testimonials', "/testimonials/\#{testimonial.id}",
         '/testimonials/nps_responses', "/testimonials/nps_responses/\#{nps_response.id}"].each do |path|
          get path
          assert_response :ok, path
        end
        assert_includes response.body, 'data-host-admin-layout'
        assert_includes response.body, 'data-testimonials-dashboard'
        assert_equal HostAdminBaseController, Testimonials::DashboardController.superclass
      end
    end
  RUBY

  test 'the dashboard renders when it inherits a host base controller' do
    root = File.expand_path('../..', __dir__)
    # A database of its own: test_helper recreates the tables, which would pull
    # them out from under the tests in this process.
    Dir.mktmpdir do |dir|
      output, status = Open3.capture2e({ 'DATABASE_URL' => "sqlite3:#{dir}/test.sqlite3" }, Gem.ruby,
                                       "-I#{root}/test", "-I#{root}/lib", '-e', SCRIPT, chdir: root)

      assert_predicate status, :success?, output
    end
  end
end
