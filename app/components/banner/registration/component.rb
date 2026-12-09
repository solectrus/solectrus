# The banner that asks for the missing registration.
#
# It is rendered only while `ApplicationHelper#banner?` is true, and that asks
# for a missing registration. So `registration_status` is always `unregistered`
# or `pending` here. There is no text for any other one, and the banner would
# show an empty bar with a button.
class Banner::Registration::Component < ViewComponent::Base
  def initialize(registration_status:, admin:)
    super()

    @registration_status = registration_status.to_s.inquiry
    @admin = admin
  end

  attr_reader :registration_status, :admin

  delegate :pending?, :unregistered?, to: :registration_status

  # with_content raises on nil, so a status without a text keeps the empty bar
  def call
    render Banner::Component.new(button:, dismiss:).with_content(text.to_s)
  end

  private

  def text
    if !admin
      t('.login_to_register')
    elsif pending?
      t('.pending')
    elsif unregistered?
      t('.unregistered')
    end
  end

  def button
    if admin
      { href: registration_path, label: t('.button_to_register'), icon: 'id-card', data: { turbo: 'false' } }
    else
      { href: new_session_path, label: t('layout.login') }
    end
  end

  def dismiss
    { href: registration_path(status: 'snooze'), title: t('.snooze'), data: { turbo_prefetch: false } } if admin
  end
end
