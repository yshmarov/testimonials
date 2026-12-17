# frozen_string_literal: true

require 'test_helper'

# The dashboard's JSON: what dashboard.js reads and writes.
class QueueTest < ActionDispatch::IntegrationTest
  PIXEL = File.expand_path('../fixtures/files/pixel.png', __dir__)

  setup { as_admin! }

  def create_testimonial(**attrs)
    Testimonials::Testimonial.create!({ kind: 'text', body: 'Wonderful tool', name: 'Ada' }.merge(attrs))
  end

  def queue(**params)
    get '/testimonials/dashboard/testimonials', params: params
    assert_response :ok
    response.parsed_body
  end

  def excerpts(**) = queue(**)['testimonials'].map { |row| row['excerpt'] }

  def token
    get '/testimonials/dashboard/testimonials/token'
    response.parsed_body['token']
  end

  # A host's uuid keys carry no order, so the list may not lean on ids.
  test 'the list is newest first by time, whatever the ids say' do
    create_testimonial(body: 'newest')
    create_testimonial(body: 'older', created_at: 1.day.ago)
    Testimonials::NpsResponse.create!(score: 9, comment: 'newest')
    Testimonials::NpsResponse.create!(score: 9, comment: 'older', created_at: 1.day.ago)

    assert_equal %w[newest older], excerpts
    assert_equal %w[newest older], Testimonials::Testimonial.featured_first.pluck(:body)
    assert_equal %w[newest older], Testimonials::NpsResponse.newest_first.pluck(:comment)
  end

  test 'every endpoint is behind authorize_admin' do
    testimonial = create_testimonial
    nps_response = Testimonials::NpsResponse.create!(score: 9)
    Testimonials.config.authorize_admin = ->(_request) { false }
    path = "/testimonials/dashboard/testimonials/#{testimonial.id}"
    nps_path = "/testimonials/dashboard/nps_responses/#{nps_response.id}"

    [[:get, '/testimonials/dashboard/testimonials'], [:get, '/testimonials/dashboard/testimonials/token'],
     [:get, path], [:patch, path], [:delete, path],
     [:get, '/testimonials/dashboard/nps_responses'], [:get, '/testimonials/dashboard/nps_responses/token'],
     [:get, nps_path]].each do |verb, url|
      public_send(verb, url)
      assert_response :forbidden, "#{verb} #{url}"
    end
    assert Testimonials::Testimonial.exists?(testimonial.id)
  end

  test 'lists pending testimonials with a count for every status' do
    create_testimonial(rating: 5, title_company: 'Analytical Engines', featured: true)
    create_testimonial(body: 'Approved one', status: 'approved')

    data = queue

    assert_equal 'pending', data['status']
    assert_equal({ 'pending' => 1, 'approved' => 1, 'archived' => 0 }, data['counts'])
    assert_equal([%w[text Text], %w[video Video]], data['kinds'].map { |kind| kind.values_at('value', 'label') })
    row = data['testimonials'].sole
    assert_equal ['Wonderful tool', 'Ada', 'Analytical Engines', 5, true, false],
                 row.values_at('excerpt', 'name', 'title_company', 'rating', 'featured', 'consent_given')
  end

  test 'a row carries no email, and a long text is cut' do
    create_testimonial(body: 'x' * 300, email: 'ada@example.com')

    row = queue['testimonials'].sole

    assert_operator row['excerpt'].length, :<=, 120
    assert_not_includes row.to_json, 'ada@example.com'
  end

  test 'searches text, name, and email, case-insensitively' do
    create_testimonial(body: 'Dark mode please')
    create_testimonial(body: 'Broken button', email: 'darko@example.com')
    create_testimonial(body: 'Slow page', name: 'Darkroom')
    create_testimonial(body: 'Something different')

    assert_equal ['Slow page', 'Broken button', 'Dark mode please'], excerpts(q: 'DARK')
  end

  test 'treats LIKE wildcards in the query literally' do
    create_testimonial(body: 'Discount is 100% off')
    create_testimonial(body: 'Plain message')

    assert_equal ['Discount is 100% off'], excerpts(q: '100%')
  end

  test 'filters by status and kind' do
    create_testimonial(body: 'Approved text', status: 'approved')
    create_testimonial(body: nil, kind: 'video', status: 'approved')

    assert_equal ['Approved text'], excerpts(status: 'approved', kind: 'text')
    assert_equal [nil], excerpts(status: 'approved', kind: 'video')
  end

  test 'an unknown status, kind or page falls back instead of failing' do
    create_testimonial

    assert_equal ['Wonderful tool'], excerpts(status: 'nope', kind: 'nope', page: '-3')
  end

  test 'pages through the queue' do
    51.times { |n| create_testimonial(body: "Review #{n}") }

    assert_equal [50, true], [queue['testimonials'].size, queue['more']]
    assert_equal [['Review 0'], false], [excerpts(page: 2), queue(page: 2)['more']]
  end

  test 'one testimonial comes with everything its panel shows' do
    testimonial = create_testimonial(email: 'ada@example.com', rating: 4, best_line: 'Wonderful', source: 'page',
                                     page_url: 'http://example.com/x', locale: 'en', user_agent: 'Firefox',
                                     consent_given: true, consent_text: 'Public, with my name')

    get "/testimonials/dashboard/testimonials/#{testimonial.id}"

    data = response.parsed_body['testimonial']
    assert_equal ['Wonderful tool', 'Wonderful', 'ada@example.com', 'Collection page', 'http://example.com/x',
                  'en', 'Firefox', 'Public, with my name'],
                 data.values_at('body', 'best_line', 'email', 'source_label', 'page_url', 'locale', 'user_agent',
                                'consent_text')
    assert_nil data['video_url']
  end

  test 'a private testimonial says so when it has no consent text' do
    testimonial = create_testimonial

    get "/testimonials/dashboard/testimonials/#{testimonial.id}"

    assert_equal 'Private use only. Not served by the read API.',
                 response.parsed_body.dig('testimonial', 'consent_text')
  end

  test 'media is served by the engine media routes, never by a blob URL' do
    testimonial = create_testimonial(kind: 'video', body: nil)
    testimonial.video_file.attach(io: StringIO.new('bytes'), filename: 'a.webm', content_type: 'video/webm')
    testimonial.poster.attach(io: File.open(PIXEL), filename: 'p.png', content_type: 'image/png')
    testimonial.avatar.attach(io: File.open(PIXEL), filename: 'a.png', content_type: 'image/png')

    get "/testimonials/dashboard/testimonials/#{testimonial.id}"

    data = response.parsed_body['testimonial']
    id = testimonial.id
    assert_equal ["/testimonials/#{id}/video", "/testimonials/#{id}/video?download=1", "/testimonials/#{id}/poster",
                  "/testimonials/#{id}/avatar"],
                 data.values_at('video_url', 'download_url', 'poster_url', 'avatar_url')
    assert_equal true, queue['testimonials'].sole['video']
  end

  test 'an unknown id is a JSON 404' do
    get '/testimonials/dashboard/testimonials/0'

    assert_response :not_found
    assert_equal ['Not found'], response.parsed_body['errors']
  end

  test 'updates the status, the feature flag and the best line, and refuses a status that does not exist' do
    testimonial = create_testimonial

    patch "/testimonials/dashboard/testimonials/#{testimonial.id}", params: { testimonial: { status: 'approved' } }
    assert_response :ok
    assert_equal 'approved', response.parsed_body.dig('testimonial', 'status')

    patch "/testimonials/dashboard/testimonials/#{testimonial.id}", params: { testimonial: { featured: 'true' } }
    assert_response :ok
    assert testimonial.reload.featured

    patch "/testimonials/dashboard/testimonials/#{testimonial.id}", params: { testimonial: { best_line: 'Wonderful' } }
    assert_equal 'Wonderful', response.parsed_body.dig('testimonial', 'best_line')
    assert_equal 'Wonderful', testimonial.reload.quote

    patch "/testimonials/dashboard/testimonials/#{testimonial.id}", params: { testimonial: { status: 'nope' } }
    assert_response :unprocessable_entity
    assert_predicate response.parsed_body['errors'], :any?
    assert_equal 'approved', testimonial.reload.status
  end

  test 'the customer\'s words cannot be edited from the dashboard' do
    testimonial = create_testimonial

    patch "/testimonials/dashboard/testimonials/#{testimonial.id}", params: { testimonial: { body: 'Rewritten' } }

    assert_equal 'Wonderful tool', testimonial.reload.body
  end

  test 'deletes a testimonial' do
    testimonial = create_testimonial

    delete "/testimonials/dashboard/testimonials/#{testimonial.id}"

    assert_response :no_content
    assert_not Testimonials::Testimonial.exists?(testimonial.id)
  end

  test 'the list loads its attachments once, however many rows it has' do
    queries = lambda do
      seen = []
      count = ->(*, payload) { seen << payload[:sql] if payload[:sql].include?('active_storage_attachments') }
      ActiveSupport::Notifications.subscribed(count, 'sql.active_record') { queue }
      seen.size
    end
    create_testimonial
    queue
    before = queries.call
    3.times { create_testimonial }

    assert_equal before, queries.call
  end

  test 'the token moves with anything the list shows' do
    testimonial = create_testimonial
    tokens = [token]
    create_testimonial
    tokens << token
    testimonial.update!(status: 'approved', updated_at: 1.minute.from_now)
    tokens << token
    testimonial.destroy!
    tokens << token

    assert_equal tokens.uniq, tokens
    assert_equal token, queue['token']
  end

  test 'the old form endpoints are gone' do
    testimonial = create_testimonial

    patch "/testimonials/#{testimonial.id}", params: { testimonial: { status: 'approved' } }
    assert_response :not_found
    delete "/testimonials/#{testimonial.id}"
    assert_response :not_found

    assert_equal 'pending', testimonial.reload.status
  end

  test 'writes need the CSRF token' do
    testimonial = create_testimonial
    ActionController::Base.allow_forgery_protection = true

    delete "/testimonials/dashboard/testimonials/#{testimonial.id}"

    assert_response :unprocessable_entity
    assert Testimonials::Testimonial.exists?(testimonial.id)

    get '/testimonials'
    csrf = JSON.parse(css_select('script[data-testimonials-dashboard]').first.text)['csrf_token']
    delete "/testimonials/dashboard/testimonials/#{testimonial.id}", headers: { 'X-CSRF-Token' => csrf }

    assert_response :no_content
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test 'the public read API keeps serving what it did, with no email' do
    create_testimonial(status: 'approved', consent_given: true, email: 'ada@example.com')
    Testimonials.config.public_api = true

    get '/testimonials/api/testimonials'

    assert_response :ok
    assert_equal '*', response.headers['Access-Control-Allow-Origin']
    assert_not_includes response.body, 'ada@example.com'
  end

  # --- NPS -------------------------------------------------------------------

  def create_nps(**attrs)
    Testimonials::NpsResponse.create!({ score: 10, comment: 'Superb' }.merge(attrs))
  end

  test 'lists NPS responses, newest first, with the band each one is in' do
    create_nps(score: 9, comment: 'First')
    create_nps(score: 7, comment: nil, name: 'Grace', email: 'grace@example.com')
    create_nps(score: 3, author_id: '42')

    get '/testimonials/dashboard/nps_responses'

    assert_response :ok
    rows = response.parsed_body['nps_responses']
    assert_equal(%w[detractor passive promoter],
                 rows.map { |row| row['band'] })
    assert_equal(['#42', 'Grace', nil], rows.map { |row| row['name'] })
    assert_equal([nil, 'grace@example.com', nil], rows.map { |row| row['email'] })
    assert_equal [false, 1], [response.parsed_body['more'], response.parsed_body['page']]
  end

  test 'pages through the NPS responses' do
    51.times { |n| create_nps(comment: "Comment #{n}") }

    get '/testimonials/dashboard/nps_responses'
    assert_equal [50, true], [response.parsed_body['nps_responses'].size, response.parsed_body['more']]

    get '/testimonials/dashboard/nps_responses', params: { page: 2 }
    assert_equal(['Comment 0'], response.parsed_body['nps_responses'].map { |row| row['comment'] })
  end

  test 'one NPS response comes with its source details, and an unknown id is a JSON 404' do
    response_record = create_nps(page_url: 'http://example.com/x', locale: 'en', user_agent: 'Firefox')

    get "/testimonials/dashboard/nps_responses/#{response_record.id}"

    data = response.parsed_body['nps_response']
    assert_equal ['http://example.com/x', 'en', 'Firefox'], data.values_at('page_url', 'locale', 'user_agent')

    get '/testimonials/dashboard/nps_responses/0'
    assert_response :not_found
    assert_equal ['Not found'], response.parsed_body['errors']
  end

  test 'NPS responses cannot be changed from the dashboard' do
    response_record = create_nps

    patch "/testimonials/dashboard/nps_responses/#{response_record.id}", params: { nps_response: { score: 0 } }
    assert_response :not_found
    delete "/testimonials/dashboard/nps_responses/#{response_record.id}"
    assert_response :not_found

    assert_equal 10, response_record.reload.score
  end

  test 'the NPS token moves with a new response' do
    create_nps
    get '/testimonials/dashboard/nps_responses/token'
    before = response.parsed_body['token']

    create_nps
    get '/testimonials/dashboard/nps_responses/token'

    assert_not_equal before, response.parsed_body['token']
  end

  test 'the NPS JSON is a JSON 404 while config.nps is off' do
    response_record = create_nps
    Testimonials.config.nps = false

    ['/testimonials/dashboard/nps_responses', '/testimonials/dashboard/nps_responses/token',
     "/testimonials/dashboard/nps_responses/#{response_record.id}"].each do |path|
      get path

      assert_response :not_found, path
      assert_equal ['Not found'], response.parsed_body['errors'], path
    end
  end
end
