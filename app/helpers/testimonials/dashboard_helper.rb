# frozen_string_literal: true

module Testimonials
  module DashboardHelper
    # The labels dashboard.js renders with, from the engine's translations, so
    # the dashboard speaks the request's locale without a second copy of them.
    # Name in the config => translation key under `testimonials`, and its
    # default.
    COMMON_STRINGS = {
      empty: ['dashboard.empty', 'Nothing here yet.'],
      newer: ['dashboard.newer', '← Newer'],
      older: ['dashboard.older', 'Older →'],
      from: ['dashboard.from', 'From'],
      email: ['dashboard.email', 'Email'],
      page: ['dashboard.page', 'Page'],
      locale: ['dashboard.locale', 'Locale'],
      browser: ['dashboard.browser', 'Browser'],
      received: ['dashboard.received', 'Received']
    }.each_value(&:freeze).freeze

    TESTIMONIAL_STRINGS = {
      list: ['dashboard.testimonials', 'Testimonials'],
      current: ['dashboard.current_testimonial', 'Current testimonial'],
      kind: ['dashboard.kind', 'Type'],
      all_kinds: ['dashboard.all_kinds', 'All kinds'],
      search: ['dashboard.search', 'Search'],
      search_placeholder: ['dashboard.search_placeholder', 'Search text, name, email…'],
      back: ['dashboard.back', '← All testimonials'],
      select: ['dashboard.select_testimonial', 'Select a testimonial'],
      select_hint: ['dashboard.select_testimonial_hint',
                    'Open a review from the list to approve, feature, or tune the best line.'],
      video: ['kinds.video', 'Video'],
      testimonial: ['dashboard.testimonial', 'Testimonial'],
      status: ['dashboard.status', 'Status'],
      featured: ['dashboard.featured', 'Featured'],
      rating: ['dashboard.rating', 'Rating'],
      consent: ['dashboard.consent', 'Consent'],
      source: ['dashboard.source', 'Source'],
      download_video: ['dashboard.download_video', 'Download video'],
      best_line: ['dashboard.best_line', 'Best line'],
      best_line_hint: ['dashboard.best_line_hint',
                       'The quote your site will show. Leave blank to use the full text. ' \
                       'For videos, type the best thing they said.'],
      save_best_line: ['dashboard.save_best_line', 'Save'],
      feature: ['dashboard.feature', 'Feature'],
      unfeature: ['dashboard.unfeature', 'Unfeature'],
      delete: ['dashboard.delete', 'Delete'],
      delete_confirm: ['dashboard.delete_confirm', 'Delete this testimonial?']
    }.each_value(&:freeze).freeze

    NPS_STRINGS = {
      list: ['dashboard.nps_responses', 'NPS responses'],
      current: ['dashboard.current_nps_response', 'Current NPS response'],
      back: ['dashboard.back_to_nps', '← All responses'],
      select: ['dashboard.select_response', 'Select a response'],
      select_hint: ['dashboard.select_response_hint',
                    'Open a score from the list to review the comment and source details.'],
      no_comment: ['dashboard.no_comment', 'No comment']
    }.each_value(&:freeze).freeze

    STRINGS = {
      testimonials: COMMON_STRINGS.merge(TESTIMONIAL_STRINGS).freeze,
      nps: COMMON_STRINGS.merge(NPS_STRINGS).freeze
    }.freeze

    # Everything dashboard.js needs to render one page: which list and page it
    # is, where the JSON lives, the CSRF token for writes (here rather than in
    # a meta tag, which a host layout may not carry) and the labels. Each
    # section carries only its own: the testimonials page names no NPS path or
    # label, since an install may have no NPS table at all.
    def testimonials_dashboard_config(section, mode, **extra)
      mount = root_path.chomp('/')
      strings = STRINGS.fetch(section).transform_values { |(key, default)| t("testimonials.#{key}", default: default) }
      strings.merge!(testimonial_statuses) if section == :testimonials

      {
        section: section,
        mode: mode,
        api: "#{mount}/dashboard",
        index_path: section == :nps ? nps_responses_path : (mount.presence || '/'),
        csrf_token: form_authenticity_token,
        locale: I18n.locale,
        strings: strings,
        **extra
      }
    end

    # The config as an inline JSON block, safe inside <script>: json_escape
    # turns <, > and & into \u escapes, so no value can close the tag early.
    def testimonials_dashboard_config_tag(config)
      tag.script(raw(json_escape(config.to_json)), type: 'application/json', data: { testimonials_dashboard: '' })
    end

    private

    def testimonial_statuses
      statuses = Testimonials::Testimonial::STATUSES
      labels = statuses.index_with { |status| t("testimonials.statuses.#{status}", default: status.humanize) }
      moves = statuses.to_h do |status|
        [:"move_to_#{status}",
         t("testimonials.dashboard.move_to_#{status}", default: "Mark #{status.humanize.downcase}")]
      end
      { statuses: labels, **moves }
    end
  end
end
