# frozen_string_literal: true

require 'test_helper'

class WidgetSystemTest < ApplicationSystemTestCase
  test 'hands an NPS promoter through testimonial moderation into the public API' do
    Testimonials.config.video = false
    Testimonials.config.avatars = false
    Testimonials.config.public_api = true
    as_admin!

    visit '/sample'
    click_button 'Open NPS'

    within '#tml-overlay' do
      assert_text 'How likely are you to recommend'
      click_button '10'
      fill_in "What's the main reason for your score? (optional)", with: 'The workflow is effortless.'
      click_button 'Send'

      assert_text 'Glad to hear it! Mind saying that publicly?'
      fill_in 'Your testimonial', with: 'This is the clearest Rails workflow I have used.'
      fill_in 'Your name', with: 'Grace Hopper'
      fill_in 'Your email', with: 'grace@example.com'
      click_button 'Send'
      assert_text 'Thank you so much!'
    end

    assert_equal 10, Testimonials::NpsResponse.last.score
    testimonial = Testimonials::Testimonial.last
    assert_equal 'nps', testimonial.source
    assert_equal 'pending', testimonial.status

    visit '/testimonials'
    click_link 'This is the clearest Rails workflow I have used.'
    within '.detail-panel' do
      click_button 'Approve'
    end
    assert_selector '.detail-panel .status-approved', text: 'Approved'

    visit '/testimonials/api/testimonials'
    assert_text 'This is the clearest Rails workflow I have used.'
    assert_no_text 'grace@example.com'
  end

  # The dialog's focus trap wraps at the last control it finds, so the hidden
  # field has to come before the buttons, or Tab from Send walks into it.
  test 'the honeypot comes before the buttons of the dialog\'s forms' do
    Testimonials.config.video = false
    Testimonials.config.avatars = false
    visit '/sample'

    click_button 'Open NPS'
    within('#tml-overlay') { click_button '9' }
    assert_selector '#tml-overlay input[name=website]', visible: :all
    assert_equal 'Send', last_control_in_dialog

    visit '/sample'
    click_button 'Leave a review'
    find('#tml-overlay .tml-star[aria-label="Rate 5 of 5"]').click
    assert_selector '#tml-overlay input[name=website]', visible: :all
    assert_equal 'Send', last_control_in_dialog
    assert_equal false, page.evaluate_script("document.querySelector('#tml-overlay input[name=website]').tabIndex >= 0")
  end

  test 'a bot that fills the honeypot is told thank you, and nothing is stored' do
    Testimonials.config.video = false
    visit '/testimonials/new'
    page.execute_script("document.querySelector('input[name=website]').value = 'https://spam.example'")

    fill_in 'Your testimonial', with: 'Buy cheap watches'
    fill_in 'Your name', with: 'Bot'
    fill_in 'Your email', with: 'bot@example.com'
    click_button 'Send'

    assert_text 'Thank you so much!'
    assert_equal(0, Testimonials::Testimonial.uncached { Testimonials::Testimonial.count })
  end

  test 'a bot that fills the honeypot on the NPS page is not counted' do
    visit '/testimonials/nps/new'
    click_button '3'
    page.execute_script("document.querySelector('input[name=website]').value = 'https://spam.example'")
    click_button 'Send'

    assert_text 'Thank you so much!'
    assert_equal(0, Testimonials::NpsResponse.uncached { Testimonials::NpsResponse.count })
  end

  test 'follows the color scheme of the page, and the system where the page has none' do
    emulate_system_color_scheme('dark')
    visit '/sample'
    page.execute_script('window.Testimonials.open()')
    assert_widget_scheme 'dark'

    declare_page_color_scheme('light')
    assert_widget_scheme 'light'

    emulate_system_color_scheme('light')
    declare_page_color_scheme('dark')
    assert_widget_scheme 'dark'

    declare_page_color_scheme('light dark')
    assert_widget_scheme 'light'
  ensure
    page.driver.browser.execute_cdp('Emulation.setEmulatedMedia', features: [])
  end

  private

  def emulate_system_color_scheme(scheme)
    page.driver.browser.execute_cdp('Emulation.setEmulatedMedia',
                                    features: [{ name: 'prefers-color-scheme', value: scheme }])
  end

  def declare_page_color_scheme(scheme)
    page.execute_script('document.documentElement.style.colorScheme = arguments[0]', scheme)
  end

  def assert_widget_scheme(scheme)
    surface = { 'light' => '255, 255, 255', 'dark' => '26, 31, 38' }.fetch(scheme)
    assert_selector '#tml-dialog', style: { 'background-color' => /\(#{surface}\b/ }
  end

  def last_control_in_dialog
    page.evaluate_script(<<~JS)
      (function () {
        var all = document.querySelectorAll("#tml-overlay button, #tml-overlay select, #tml-overlay textarea, #tml-overlay input, #tml-overlay a[href], #tml-overlay video");
        return all[all.length - 1].textContent;
      })()
    JS
  end
end
