# frozen_string_literal: true

module Testimonials
  # The testimonial queue as JSON: every read and write the dashboard makes,
  # for dashboard.js. Gated by config.authorize_admin and scoped to the
  # request's tenant, so a cross-tenant or unknown id is a 404. A refused
  # change is a 422 with { errors: [...] }, never a redirect with a flash.
  #
  # Inherits DashboardController, so a host's base_controller_class and its
  # CSRF setup apply here too. Writes need the X-CSRF-Token header. The
  # serializer is this controller's own: these rows carry emails, which the
  # public read API (Api::TestimonialsController) never does.
  class QueueController < DashboardController
    PER_PAGE = 50

    before_action :set_testimonial, except: %i[index token]

    # GET dashboard/testimonials?status=&kind=&q=&page=
    def index
      status = Testimonial::STATUSES.include?(params[:status]) ? params[:status] : 'pending'
      page = params[:page].to_i.clamp(1, 1_000_000)
      rows = filtered(with_videos(tenant_scope.where(status: status)))
             .newest_first.offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
      counts = tenant_scope.group(:status).count

      render json: {
        status: status,
        counts: Testimonial::STATUSES.index_with { |name| counts.fetch(name, 0) },
        kinds: Testimonial::KINDS.map { |kind| { value: kind, label: kind_label(kind) } },
        page: page,
        more: rows.size > PER_PAGE,
        token: queue_token,
        testimonials: rows.first(PER_PAGE).map { |testimonial| row_json(testimonial) }
      }
    end

    # GET dashboard/testimonials/token — cheap: changes whenever the list would.
    def token
      render json: { token: queue_token }
    end

    # GET dashboard/testimonials/:id
    def show
      render_testimonial
    end

    # PATCH dashboard/testimonials/:id — testimonial[status, featured, best_line].
    def update
      @testimonial.update!(params.require(:testimonial).permit(:status, :featured, :best_line))
      render_testimonial
    rescue ActiveRecord::RecordInvalid => e
      render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
    end

    # DELETE dashboard/testimonials/:id
    def destroy
      @testimonial.destroy!
      head :no_content
    end

    private

    def set_testimonial
      @testimonial = tenant_scope.find_by(id: params[:id])
      render json: { errors: ['Not found'] }, status: :not_found unless @testimonial
    end

    def render_testimonial
      render json: { testimonial: testimonial_json(@testimonial) }
    end

    # Loaded with the rows: each says whether it has a video.
    def with_videos(scope)
      scope.respond_to?(:with_attached_video_file) ? scope.with_attached_video_file : scope
    end

    def filtered(scope)
      scope = scope.where(kind: params[:kind]) if Testimonial::KINDS.include?(params[:kind])
      query = params[:q].to_s.strip
      query.empty? ? scope : search(scope, query)
    end

    # Case-insensitive match on the free-text columns. LOWER() keeps it
    # portable across SQLite/PostgreSQL/MySQL, and the explicit ESCAPE makes
    # the sanitized backslash escapes work on SQLite, which has no default
    # LIKE escape character.
    def search(scope, query)
      scope.where(
        "LOWER(COALESCE(body, '')) LIKE :q ESCAPE '\\' OR LOWER(COALESCE(name, '')) LIKE :q ESCAPE '\\' " \
        "OR LOWER(COALESCE(email, '')) LIKE :q ESCAPE '\\'",
        q: "%#{Testimonial.sanitize_sql_like(query.downcase)}%"
      )
    end

    # Changes with every new, edited or deleted testimonial in the tenant.
    def queue_token
      [tenant_scope.count, tenant_scope.maximum(:updated_at)&.to_f].join('-')
    end

    def kind_label(kind)
      t("testimonials.kinds.#{kind}", default: kind.humanize)
    end

    # One row of the list.
    def row_json(testimonial)
      {
        id: testimonial.id,
        status: testimonial.status,
        kind_label: kind_label(testimonial.kind),
        rating: testimonial.rating,
        excerpt: testimonial.body.presence&.truncate(120),
        name: testimonial.display_name,
        title_company: testimonial.title_company.presence,
        featured: testimonial.featured?,
        consent_given: testimonial.consent_given?,
        video: testimonial.video_attached?,
        created_at: testimonial.created_at.iso8601
      }
    end

    def testimonial_json(testimonial)
      row_json(testimonial).merge(
        body: testimonial.body.presence,
        best_line: testimonial.best_line,
        email: testimonial.email.presence,
        consent_text: consent_text(testimonial),
        source_label: t("testimonials.sources.#{testimonial.source}", default: testimonial.source.humanize),
        page_url: testimonial.page_url.presence,
        locale: testimonial.locale.presence,
        user_agent: testimonial.user_agent.presence,
        **media_json(testimonial)
      )
    end

    def consent_text(testimonial)
      return testimonial.consent_text if testimonial.consent_given?

      testimonial.consent_text.presence ||
        t('testimonials.dashboard.no_consent', default: 'Private use only. Not served by the read API.')
    end

    # At the engine's gated media routes, never a public blob URL.
    def media_json(testimonial)
      {
        video_url: (testimonial_video_path(testimonial) if testimonial.video_attached?),
        download_url: (testimonial_video_path(testimonial, download: 1) if testimonial.video_attached?),
        poster_url: (testimonial_poster_path(testimonial) if testimonial.poster_attached?),
        avatar_url: (testimonial_avatar_path(testimonial) if testimonial.avatar_attached?)
      }
    end
  end
end
