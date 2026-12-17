# frozen_string_literal: true

module Testimonials
  # The NPS responses as JSON, for dashboard.js. Read-only. Gated like
  # QueueController, scoped to the request's tenant, and a 404 for everything
  # while config.nps is off: an install run with --skip-nps has no table behind
  # it. The serializer is its own: these rows carry emails.
  class NpsQueueController < DashboardController
    PER_PAGE = 50

    before_action :require_nps
    before_action :set_response, only: :show

    # GET dashboard/nps_responses?page=
    def index
      page = params[:page].to_i.clamp(1, 1_000_000)
      rows = responses.newest_first.offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a

      render json: {
        page: page,
        more: rows.size > PER_PAGE,
        token: queue_token,
        nps_responses: rows.first(PER_PAGE).map { |response| row_json(response) }
      }
    end

    # GET dashboard/nps_responses/token — cheap: changes whenever the list would.
    def token
      render json: { token: queue_token }
    end

    # GET dashboard/nps_responses/:id
    def show
      render json: { nps_response: response_json(@nps_response) }
    end

    private

    def require_nps
      render json: { errors: ['Not found'] }, status: :not_found unless Testimonials.config.nps
    end

    def set_response
      @nps_response = responses.find_by(id: params[:id])
      render json: { errors: ['Not found'] }, status: :not_found unless @nps_response
    end

    def responses
      NpsResponse.for_tenant(current_tenant)
    end

    # Changes with every new or deleted response. By time rather than by id:
    # PostgreSQL before 18 has no MAX for a uuid key.
    def queue_token
      [responses.count, responses.maximum(:updated_at)&.to_f].join('-')
    end

    def row_json(response)
      {
        id: response.id,
        score: response.score,
        band: band(response),
        comment: response.comment.presence,
        name: response.name.presence || (response.author_id.present? ? "##{response.author_id}" : nil),
        email: response.email.presence,
        created_at: response.created_at.iso8601
      }
    end

    def response_json(response)
      row_json(response).merge(
        page_url: response.page_url.presence,
        locale: response.locale.presence,
        user_agent: response.user_agent.presence
      )
    end

    def band(response)
      if response.promoter? then 'promoter'
      elsif response.detractor? then 'detractor'
      else 'passive'
      end
    end
  end
end
