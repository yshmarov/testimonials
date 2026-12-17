# frozen_string_literal: true

module Testimonials
  # The NPS side of the dashboard: overall score, then a shell that dashboard.js
  # fills with the response list from NpsQueueController.
  class NpsResponsesController < DashboardController
    # An install run with --skip-nps has no table behind these pages, and the
    # nav already hides the tab whenever config.nps is off.
    before_action :require_nps

    def index
      scope = NpsResponse.for_tenant(current_tenant)
      @score = NpsResponse.score(scope)
      @band = NpsResponse.band(@score)
      @total = scope.count
      @promoters = scope.where(score: 9..10).count
      @passives = scope.where(score: 7..8).count
      @detractors = scope.where(score: 0..6).count
    end

    # 404s here, before any JavaScript runs, for an id outside the tenant.
    def show
      @response = NpsResponse.for_tenant(current_tenant).find(params[:id])
    end

    private

    def require_nps
      head :not_found unless Testimonials.config.nps
    end
  end
end
