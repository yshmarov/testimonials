# frozen_string_literal: true

require 'test_helper'

class DashboardSystemTest < ApplicationSystemTestCase
  setup do
    as_admin!
    ActionController::Base.allow_forgery_protection = true
    @testimonial = create_testimonial(body: 'Wonderful tool')
  end

  teardown { ActionController::Base.allow_forgery_protection = false }

  def create_testimonial(**attrs)
    Testimonials::Testimonial.create!({ kind: 'text', body: 'Great', name: 'Ada', rating: 4 }.merge(attrs))
  end

  # The server runs on this connection, with its query cache on: ask the
  # database, not the cache of an earlier answer.
  def stored?(testimonial)
    Testimonials::Testimonial.uncached { Testimonials::Testimonial.exists?(testimonial.id) }
  end

  test 'opening, filtering and searching happen in place, and Back walks through them' do
    create_testimonial(body: nil, kind: 'video', name: 'Grace')
    visit '/testimonials'
    page.execute_script('window.samePage = true')

    click_link 'Wonderful tool'
    assert_selector '.detail-panel .message', text: 'Wonderful tool'
    assert_selector '.record-row.active[aria-current]', text: 'Wonderful tool'
    assert_current_path "/testimonials?testimonial_id=#{@testimonial.id}"

    select 'Video', from: 'kind'
    assert_no_selector '.record-row', text: 'Wonderful tool'
    assert_selector '.empty-state'

    fill_in 'q', with: 'nothing like it'
    click_button 'Search'
    assert_selector '.record-list .empty'

    page.go_back
    assert_selector '.record-row', text: 'Grace'
    page.go_back
    assert_selector '.detail-panel .message', text: 'Wonderful tool'
    assert page.evaluate_script('window.samePage'), 'the page was reloaded'
  end

  test 'a status change moves the testimonial to its tab and keeps it open, on both pages' do
    ["/testimonials?testimonial_id=#{@testimonial.id}", "/testimonials/#{@testimonial.id}"].each do |path|
      @testimonial.update!(status: 'pending')
      visit path
      within('.detail-panel .actions') { click_button 'Approve' }

      assert_selector '.detail-panel dl .status-approved', text: 'Approved'
      assert_predicate @testimonial.reload, :approved?
    end

    visit "/testimonials?testimonial_id=#{@testimonial.id}"
    assert_selector '.tabs a', text: /Pending\s+0/
    assert_selector '.tabs a', text: /Approved\s+1/
    assert_no_selector '.record-list .record-row'
    click_link 'Approved'
    assert_selector '.record-list .record-row', text: 'Wonderful tool'
  end

  test 'featuring, and saving a best line, keep the panel in place' do
    visit "/testimonials?testimonial_id=#{@testimonial.id}"

    click_button 'Feature'
    assert_selector '.detail-panel dl .badge', text: 'Featured'
    assert_button 'Unfeature'
    assert_selector '.record-row', text: 'Wonderful tool'
    assert @testimonial.reload.featured

    fill_in 'testimonial[best_line]', with: 'Wonderful'
    click_button 'Save'
    assert_field 'testimonial[best_line]', with: 'Wonderful'
    assert_selector '.detail-panel .message', text: 'Wonderful tool'
    assert_equal 'Wonderful', @testimonial.reload.best_line
    assert_current_path "/testimonials?testimonial_id=#{@testimonial.id}"
    assert_equal 'best-line-save', page.evaluate_script('document.activeElement.className.split(" ").pop()')
  end

  test 'a change keeps the panel scrolled, and the keyboard, where they were' do
    @testimonial.update!(body: "Wonderful tool\n" * 200)
    visit "/testimonials?testimonial_id=#{@testimonial.id}"
    button = find('.actions button', text: 'Feature')
    page.execute_script('arguments[0].scrollIntoView(); arguments[0].focus()', button)
    scrolled = page.evaluate_script("document.querySelector('.detail-scroll').scrollTop")
    assert_operator scrolled, :>, 0

    button.send_keys(:enter)

    assert_button 'Unfeature'
    assert_in_delta scrolled, page.evaluate_script("document.querySelector('.detail-scroll').scrollTop"), 50
    assert_equal 'Unfeature', page.evaluate_script('document.activeElement.textContent')
  end

  test 'deleting asks first' do
    visit "/testimonials?testimonial_id=#{@testimonial.id}"

    dismiss_confirm('Delete this testimonial?') { click_button 'Delete' }
    assert stored?(@testimonial)

    accept_confirm('Delete this testimonial?') { click_button 'Delete' }
    assert_selector '.record-list .empty'
    assert_selector '.empty-state'
    assert_not stored?(@testimonial)
    assert_current_path '/testimonials'
  end

  test 'the list picks up new testimonials without losing focus or the open one' do
    visit "/testimonials?testimonial_id=#{@testimonial.id}"
    assert_selector '.detail-panel'
    page.execute_script("document.querySelector('.record-row').focus()")

    create_testimonial(body: 'Just arrived')
    page.execute_script("document.dispatchEvent(new Event('visibilitychange'))")

    assert_selector '.record-row', text: 'Just arrived'
    assert_selector '.detail-panel .message', text: 'Wonderful tool'
    assert_equal @testimonial.id.to_s,
                 page.evaluate_script("document.activeElement.getAttribute('data-record-id')")
  end

  test 'a video plays from, and downloads through, the engine media routes' do
    video = create_testimonial(kind: 'video', body: nil)
    video.video_file.attach(io: StringIO.new('bytes'), filename: 'a.webm', content_type: 'video/webm')
    video.poster.attach(io: File.open(File.expand_path('../fixtures/files/pixel.png', __dir__)),
                        filename: 'p.png', content_type: 'image/png')
    visit "/testimonials?testimonial_id=#{video.id}"

    assert_selector "video.playback[src='/testimonials/#{video.id}/video'][poster='/testimonials/#{video.id}/poster']"
    assert_selector "a[href='/testimonials/#{video.id}/video?download=1']", text: 'Download video'
    assert_selector '.record-row.active .record-side', text: '🎥'
  end

  test 'what people submit is text, and only web addresses in it are links' do
    hostile = create_testimonial(
      body: "<img src=x onerror=\"document.title='owned'\"> see https://example.com/a, javascript:alert(1)",
      name: '<b>Ada</b>', title_company: '<i>Inc</i>', page_url: 'javascript:alert(1)', email: '<u>a</u>@example.com'
    )
    visit "/testimonials?testimonial_id=#{hostile.id}"

    assert_selector '.detail-panel .message', text: '<img src=x'
    assert_no_selector '.detail-panel img'
    assert_selector '.record-meta', text: '<b>Ada</b>'
    assert_selector '.detail-panel dd', text: '<b>Ada</b> — <i>Inc</i>'
    assert_equal(['https://example.com/a'], all('.detail-panel .message a').map { |link| link['href'] })
    assert_no_selector 'a[href^="javascript"]'
    assert_equal 'Testimonials', page.title
  end

  test 'a link to a testimonial that is gone shows the list' do
    visit '/testimonials?testimonial_id=0'

    assert_selector '.empty-state'
    assert_selector '.record-row', text: 'Wonderful tool'
    assert_current_path '/testimonials'
  end

  # Turbo Drive restores a page from its cache already drawn, then runs the
  # body's scripts again.
  test 'running again on a page that is already drawn does not double it' do
    visit '/testimonials'
    assert_selector '.record-row', count: 1

    page.execute_script(<<~JS)
      var script = document.createElement('script');
      script.src = document.querySelector('script[src*="dashboard.js"]').src;
      document.body.appendChild(script);
      script.onload = function () { window.ranAgain = true; };
    JS
    assert page.evaluate_async_script(<<~JS)
      var done = arguments[0];
      setInterval(function () { if (window.ranAgain) done(true); }, 20);
    JS

    assert_selector '.dashboard-shell', count: 1
    assert_selector '.record-row', count: 1
  end

  test 'an expired CSRF token reloads the page once' do
    visit "/testimonials?testimonial_id=#{@testimonial.id}"
    assert_selector '.detail-panel .actions'
    page.execute_script("document.body.setAttribute('data-stale', '')")
    page.driver.browser.manage.delete_all_cookies

    within('.detail-panel .actions') { click_button 'Approve' }
    assert_no_selector 'body[data-stale]'
    assert_selector '.detail-panel dl .status-pending'

    within('.detail-panel .actions') { click_button 'Approve' }
    assert_selector '.detail-panel dl .status-approved'
  end

  # --- NPS -------------------------------------------------------------------

  test 'the NPS list opens a response in place, and the score marker sits on its scale' do
    Testimonials::NpsResponse.create!(score: 10, comment: 'Superb', name: 'Ada')
    Testimonials::NpsResponse.create!(score: 3, comment: '<b>Slow</b> https://example.com', email: 'x@example.com')
    visit '/testimonials/nps_responses'

    assert_selector '.nps-marker.placed'
    # 1 promoter, 1 detractor: a score of 0, the middle of the scale.
    assert_equal '50%', page.evaluate_script("document.querySelector('.nps-marker').style.left")
    assert_no_selector '.tabs'
    assert_no_selector '.filters'

    click_link 'Superb'
    assert_selector '.detail-panel .panel-head .badge.nps-promoter', text: '10'
    assert_selector '.detail-panel dd', text: 'Ada'
    assert_current_path(%r{\A/testimonials/nps_responses\?response_id=\d+\z})

    click_link '<b>Slow</b> https://example.com'
    assert_selector '.detail-panel .message', text: '<b>Slow</b> https://example.com'
    assert_no_selector '.detail-panel b'
    assert_no_selector '.detail-panel .message a'
    assert_selector '.detail-panel dd', text: 'x@example.com'
    assert_no_button 'Delete'
  end

  test 'one NPS response has a page of its own' do
    response_record = Testimonials::NpsResponse.create!(score: 9, comment: 'Superb')
    visit "/testimonials/nps_responses/#{response_record.id}"

    assert_selector '.detail-panel .message', text: 'Superb'
    assert_selector '.breadcrumb', text: "/ ##{response_record.id}"
  end

  test 'a link to an NPS response that is gone shows the list' do
    Testimonials::NpsResponse.create!(score: 9, comment: 'Superb')
    visit '/testimonials/nps_responses?response_id=0'

    assert_selector '.empty-state'
    assert_selector '.record-row', text: 'Superb'
    assert_current_path '/testimonials/nps_responses'
  end
end
