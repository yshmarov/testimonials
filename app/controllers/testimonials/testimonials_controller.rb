# frozen_string_literal: true

module Testimonials
  # The testimonial dashboard's pages. Each renders a shell — the host or gem
  # layout, the dashboard's assets and a config block — that dashboard.js fills
  # from QueueController, which does every read and write. Staff only.
  #
  # POST to the mount path is SubmissionsController — the public write endpoint
  # cannot share a controller with these, because this one inherits whatever the
  # host set as base_controller_class.
  class TestimonialsController < DashboardController
    # ?testimonial_id= selects one beside the list.
    def index; end

    # 404s here, before any JavaScript runs, for an id outside the tenant.
    def show
      @testimonial = tenant_scope.find(params[:id])
    end
  end
end
