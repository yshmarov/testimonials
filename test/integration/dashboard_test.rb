# frozen_string_literal: true

require 'test_helper'

class DashboardTest < ActionDispatch::IntegrationTest
  setup do
    @testimonial = Testimonials::Testimonial.create!(kind: 'text', body: 'Wonderful tool', name: 'Ada', rating: 4)
  end

  # The block dashboard.js reads, parsed.
  def dashboard_config
    JSON.parse(css_select('script[data-testimonials-dashboard]').first.text)
  end

  test 'is forbidden without authorize_admin' do
    get '/testimonials'
    assert_response :forbidden
  end

  # The routes used to be constrained to `id: /\d+/`, which quietly made the
  # whole gem bigint-only: a uuid-keyed host could not use uuid tables without
  # 404ing show, update, destroy and all three media routes.
  test 'record routes accept a non-integer primary key' do
    uuid = '0f8fad5b-d9cb-469f-a165-70867728950e'
    engine = Testimonials::Engine.routes

    assert_equal({ controller: 'testimonials/testimonials', action: 'show', id: uuid },
                 engine.recognize_path("/#{uuid}", method: :get))
    assert_equal({ controller: 'testimonials/queue', action: 'show', id: uuid },
                 engine.recognize_path("/dashboard/testimonials/#{uuid}", method: :get))
    assert_equal({ controller: 'testimonials/queue', action: 'update', id: uuid },
                 engine.recognize_path("/dashboard/testimonials/#{uuid}", method: :patch))
    assert_equal({ controller: 'testimonials/queue', action: 'destroy', id: uuid },
                 engine.recognize_path("/dashboard/testimonials/#{uuid}", method: :delete))
    assert_equal({ controller: 'testimonials/nps_queue', action: 'show', id: uuid },
                 engine.recognize_path("/dashboard/nps_responses/#{uuid}", method: :get))
    assert_equal({ controller: 'testimonials/media', action: 'video', id: uuid },
                 engine.recognize_path("/#{uuid}/video", method: :get))
  end

  # The fixed-name routes are declared first, so dropping the id constraint
  # must not let "/new" or "/dashboard.css" fall through to #show.
  test 'the fixed-name routes still win over the catch-all id route' do
    engine = Testimonials::Engine.routes

    assert_equal 'testimonials/collection', engine.recognize_path('/new', method: :get)[:controller]
    assert_equal 'testimonials/widgets', engine.recognize_path('/dashboard.css', method: :get)[:controller]
    assert_equal 'testimonials/widgets', engine.recognize_path('/widget.js', method: :get)[:controller]
    assert_equal 'testimonials/nps_responses', engine.recognize_path('/nps_responses', method: :get)[:controller]
    assert_equal 'testimonials/api/testimonials', engine.recognize_path('/api/testimonials', method: :get)[:controller]
    assert_equal 'testimonials/queue', engine.recognize_path('/dashboard/testimonials', method: :get)[:controller]
    assert_equal({ controller: 'testimonials/queue', action: 'token' },
                 engine.recognize_path('/dashboard/testimonials/token', method: :get))
    assert_equal({ controller: 'testimonials/nps_queue', action: 'token' },
                 engine.recognize_path('/dashboard/nps_responses/token', method: :get))
  end

  # The staff JSON carries emails and needs CSRF, so it must not share a
  # namespace with the public read API, which skips CSRF and can send open CORS.
  test 'the staff JSON is not in the public api namespace' do
    engine = Testimonials::Engine.routes

    assert_equal 'testimonials/queue', engine.recognize_path('/dashboard/testimonials', method: :get)[:controller]
    assert_raises(ActionController::RoutingError) { engine.recognize_path('/api/testimonials', method: :patch) }
    assert_raises(ActionController::RoutingError) { engine.recognize_path('/api/nps_responses', method: :get) }
  end

  test 'serves the dashboard script and stylesheet as same-origin static assets' do
    get '/testimonials/dashboard.js'
    assert_response :ok
    assert_equal 'text/javascript', response.media_type
    assert_includes response.body, 'script[data-'

    get '/testimonials/dashboard.css'
    assert_response :ok
    assert_equal 'text/css', response.media_type
    assert_includes response.body, '& .nav'
    assert_includes response.body, '.tml-show { min-height: 100vh; overflow: auto; }'
  end

  # Everything a host admin already styles. A bare `body`/`a`/`table`/`*` rule
  # or an unprefixed `.card`/`.badge`/`.tabs` here restyles the host's own
  # chrome the moment `admin_layout` loads this file into their page.
  test 'the stylesheet claims no selector outside its own namespace' do
    get '/testimonials/dashboard.css'

    top_level_selectors(response.body).each do |part|
      assert part.start_with?('.tml-', ':root'),
             "top-level selector #{part.inspect} is not namespaced to the dashboard"
    end
  end

  test 'the stylesheet prefixes every custom property' do
    get '/testimonials/dashboard.css'

    response.body.scan(/(--[a-z0-9-]+)\s*:/).flatten.uniq.each do |property|
      assert property.start_with?('--tml-'), "custom property #{property} could collide with a host's"
    end
  end

  test 'loads dashboard assets, CSP metadata, and no inline dashboard style or JS handlers' do
    as_admin!
    get '/testimonials'
    assert_includes response.body, 'name="csp-nonce"'
    assert_includes response.body, 'href="/testimonials/dashboard.css?v='
    assert_select 'script[src^="/testimonials/dashboard.js?v="][nonce]'
    refute_includes response.body, '<style>'
    refute_includes response.body, 'onchange='
    refute_includes response.body, 'onsubmit='

    get "/testimonials/#{@testimonial.id}"
    refute_includes response.body, 'onsubmit='
  end

  test 'the index is a shell that dashboard.js fills' do
    as_admin!

    get '/testimonials', params: { testimonial_id: @testimonial.id, status: 'approved' }

    assert_response :ok
    assert_select '#tml-inbox:empty'
    assert_includes response.body, 'tml-index"'
    assert_equal ['testimonials', 'index', '/testimonials/dashboard', '/testimonials'],
                 dashboard_config.values_at('section', 'mode', 'api', 'index_path')
    assert_equal 'Approved', dashboard_config.dig('strings', 'statuses', 'approved')
    assert_equal 'Approve', dashboard_config.dig('strings', 'move_to_approved')
    assert_predicate dashboard_config['csrf_token'], :present?
    assert_not_includes response.body, 'Wonderful tool'
  end

  test 'the NPS index is a shell, and its config names the NPS list' do
    as_admin!

    get '/testimonials/nps_responses'

    assert_response :ok
    assert_select '#tml-inbox:empty'
    assert_includes response.body, 'tml-nps-index'
    assert_equal ['nps', 'index', '/testimonials/dashboard', '/testimonials/nps_responses'],
                 dashboard_config.values_at('section', 'mode', 'api', 'index_path')
    assert_equal 'No comment', dashboard_config.dig('strings', 'no_comment')
  end

  test 'a label cannot close the config block early' do
    as_admin!
    I18n.backend.eager_load! # or loading the files later would undo the override
    I18n.backend.store_translations(:en, testimonials: { dashboard: { empty: '</script><b>' } })

    get '/testimonials'

    assert_equal '</script><b>', dashboard_config.dig('strings', 'empty')
    assert_not_includes response.body, '</script><b>'
  ensure
    I18n.reload!
  end

  test 'dashboard can render inside a host admin layout' do
    as_admin!
    Testimonials.config.admin_layout = 'host_admin'

    get '/testimonials'

    assert_response :ok
    assert_includes response.body, 'data-host-admin-layout="testimonials"'
    assert_select '#tml-inbox'
    # The share link lives on the page, not in the gem's nav, so a host layout
    # keeps it.
    assert_includes response.body, 'http://www.example.com/testimonials/new'

    # The assets are the whole point. They used to be declared in the gem's
    # layout, so replacing it left the dashboard unstyled and empty — and this
    # test still passed, because the dummy host layout renders neither.
    assert_includes response.body, 'href="/testimonials/dashboard.css?v='
    assert_includes response.body, 'src="/testimonials/dashboard.js?v='
    # And the wrapper the stylesheet scopes itself to.
    assert_includes response.body, 'class="tml-dashboard"'
  end

  test 'a host admin layout gets the assets on every dashboard page' do
    as_admin!
    Testimonials.config.admin_layout = 'host_admin'

    ['/testimonials', "/testimonials/#{@testimonial.id}", '/testimonials/nps_responses'].each do |path|
      get path

      assert_response :ok, "#{path} did not render"
      assert_includes response.body, 'href="/testimonials/dashboard.css?v=', "#{path} is missing the stylesheet"
      assert_includes response.body, 'src="/testimonials/dashboard.js?v=', "#{path} is missing the script"
      assert_includes response.body, 'class="tml-dashboard"', "#{path} is missing the scoping wrapper"
    end
  end

  test 'each index links to its own public page' do
    as_admin!

    get '/testimonials'
    assert_includes response.body, 'http://www.example.com/testimonials/new'
    refute_includes response.body, 'http://www.example.com/testimonials/nps/new'

    get '/testimonials/nps_responses'
    assert_includes response.body, 'http://www.example.com/testimonials/nps/new'
    refute_includes response.body, 'http://www.example.com/testimonials/new"'
  end

  test 'index share links follow the public_collection and nps switches' do
    as_admin!
    Testimonials.config.public_collection = false

    get '/testimonials'
    refute_includes response.body, '/testimonials/new'

    get '/testimonials/nps_responses'
    refute_includes response.body, '/testimonials/nps/new'

    # NPS history stays readable with NPS off, but the page it would link to
    # 404s — so the link goes away.
    Testimonials.config.public_collection = true
    Testimonials.config.nps = false
    get '/testimonials/nps_responses'
    refute_includes response.body, '/testimonials/nps/new'
  end

  test 'one testimonial has a page of its own, and an unknown one is a 404' do
    as_admin!

    get "/testimonials/#{@testimonial.id}"

    assert_response :ok
    assert_includes response.body, 'tml-show"'
    assert_equal ['testimonials', 'show', @testimonial.id],
                 dashboard_config.values_at('section', 'mode', 'record_id')
    assert_includes response.body, "/ ##{@testimonial.id}"

    get '/testimonials/0'

    assert_response :not_found
  end

  test 'the NPS score and its guide stay on the page, outside the JSON' do
    as_admin!
    [10, 10, 0].each { |score| Testimonials::NpsResponse.create!(score: score, comment: "Comment for #{score}") }

    get '/testimonials/nps_responses', params: { response_id: 1 }

    assert_response :ok
    # 2 promoters, 1 detractor of 3 → 67 - 33 = 33 (rounded)
    assert_select '.stat-nps b', text: '33'
    assert_select 'i.nps-marker[data-nps-marker="33"]'
    assert_not_includes response.body, 'Comment for'
  end

  test 'one NPS response has a page of its own, and an unknown one is a 404' do
    as_admin!
    nps_response = Testimonials::NpsResponse.create!(score: 10, comment: 'Superb', name: 'Ada')

    get "/testimonials/nps_responses/#{nps_response.id}"

    assert_response :ok
    assert_includes response.body, 'tml-show"'
    assert_equal ['nps', 'show', nps_response.id], dashboard_config.values_at('section', 'mode', 'record_id')

    get '/testimonials/nps_responses/0'

    assert_response :not_found
  end

  # A comment containing a comma used to be split as if it were a selector list,
  # which invalidates the whole list and silently drops the rule that follows.
  # Three of these gems shipped that. Nothing in a rendered stylesheet should
  # ever have comment syntax in selector position.
  test 'no selector contains comment syntax' do
    get '/testimonials/dashboard.css'

    stripped = response.body.gsub(%r{/\*.*?\*/}m, '')
    stripped.scan(/([^{}]*)\{/).flatten.each do |selector|
      refute_includes selector, '/*', "selector #{selector.strip.inspect} has an unclosed comment in it"
      refute_includes selector, '*/', "selector #{selector.strip.inspect} has a stray comment terminator"
    end
  end

  # Braces must balance once comments are removed, or a nesting bug has eaten a
  # rule somewhere.
  test 'the stylesheet braces balance' do
    get '/testimonials/dashboard.css'

    stripped = response.body.gsub(%r{/\*.*?\*/}m, '')
    assert_equal stripped.count('{'), stripped.count('}'), 'unbalanced braces in dashboard.css'
  end

  # `.x-index .container` (page frame) and `.x-dashboard .container` (component)
  # are both specificity (0,2,0), so source order is the only tiebreaker. With
  # the component layer last, every dashboard silently fell back to its base
  # container width instead of the wider one the index page asks for.
  test 'the page frame is declared after the component layer' do
    get '/testimonials/dashboard.css'

    components = response.body.index('.tml-dashboard {')
    frame = response.body.index('/* Page frame')

    refute_nil components, 'no component layer in dashboard.css'
    refute_nil frame, 'no page-frame layer in dashboard.css'
    assert frame > components,
           'the page frame must come last, or it loses every specificity tie to the component layer'
  end

  private

  # Selectors at nesting depth 0 — the ones that can reach a host's markup.
  # Anything nested inside `.tml-dashboard { ... }` is already scoped, and
  # at-rules (`@media`) are descended into rather than treated as selectors.
  def top_level_selectors(css)
    css = css.gsub(%r{/\*.*?\*/}m, '')
    selectors = []
    buffer = +''
    depth = 0

    css.each_char do |char|
      case char
      when '{'
        head = buffer.strip
        # An @media block contributes no selector of its own; its children are
        # still top level, so depth stays where it is.
        selectors.concat(head.split(',').map(&:strip).reject(&:empty?)) if depth.zero? && !head.start_with?('@')
        depth += 1 unless head.start_with?('@')
        buffer = +''
      when '}'
        depth -= 1 if depth.positive?
        buffer = +''
      when ';'
        buffer = +''
      else
        buffer << char
      end
    end

    selectors
  end
end
