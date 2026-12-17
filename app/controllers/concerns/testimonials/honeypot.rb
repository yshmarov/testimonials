# frozen_string_literal: true

module Testimonials
  # A field the widget hides from people and screen readers. Only a bot that
  # fills every field it finds sends it with a value. The two guest-facing
  # endpoints answer such a request as they would a saved one, so the bot learns
  # nothing, but store nothing and run no hook. Each includer says what a saved
  # submission answers, in `honeypot_response`, and declare the
  # `before_action :discard_honeypot` themselves: where it sits among the other
  # filters is the includer's to decide.
  module Honeypot
    extend ActiveSupport::Concern

    # The name of the field.
    HONEYPOT = :website

    private

    # Signed-in users are never checked: an account is already a better signal
    # than a field.
    def discard_honeypot
      return if params[HONEYPOT].blank? || current_author

      Rails.logger.info('[testimonials] discarded a submission that filled the honeypot')
      honeypot_response
    end
  end
end
