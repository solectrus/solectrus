# A note for a visitor that the page leaves out the days that only the admin
# sees (see Car::AdminOnlyDays), with the login. It stands out, so someone who
# only forgot to log in sees at once why the latest days are missing. On the
# desktop a `banner` has no corners, so the page can lay it across its full
# width. A phone keeps the corners and the margin of the card.
class Car::AdminOnlyNotice::Component < ViewComponent::Base
  def initialize(text:, banner: false)
    super()
    @text = text
    @banner = banner
  end

  def call
    render Ui::Notice::Component.new(tone: :attention, icon: 'lock', banner: (@banner ? :desktop : false), role: 'note') do |notice|
      notice.with_action { login_link }
      @text
    end
  end

  private

  def login_link
    link_to t('login.submit'), helpers.new_session_path(return_to: helpers.request.fullpath), data: { turbo: false }, class: 'font-semibold underline underline-offset-4 focus-ring'
  end
end
