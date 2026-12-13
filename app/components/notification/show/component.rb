class Notification::Show::Component < ViewComponent::Base
  SOLECTRUS_DOMAIN = 'solectrus.de'.freeze
  private_constant :SOLECTRUS_DOMAIN

  UTM_PARAMS = {
    'utm_source' => 'solectrus-app',
    'utm_medium' => 'notification',
  }.freeze
  private_constant :UTM_PARAMS

  def initialize(notification:)
    super()
    @notification = notification
  end

  attr_reader :notification

  delegate :title, :body, :formatted_published_at, to: :notification

  # Typography of the notification body. The line width comes from the narrow
  # modal panel, so the prose itself must not limit it again.
  #
  # The size stays at 16px on every screen. A phone had 14px here, which was
  # smaller than the list of notifications behind the panel, and this is the
  # one text on the page a user reads from end to end.
  #
  # A paragraph keeps the line height of prose, which is 1.75. The class
  # leading-relaxed had cut it to 1.625, below what prose gives on its own.
  #
  # Prose has colours of its own, which ignore dark mode. A quote and a line
  # take the colours of the app, as a quote was dark on dark before. Inline
  # code shows no backticks, which prose adds around it.
  BODY_CLASS = [
    'prose prose-base max-w-none',
    'text-fg-secondary',
    'prose-headings:text-inherit prose-headings:text-lg prose-headings:font-semibold prose-headings:mt-6 prose-headings:mb-2',
    'prose-p:my-4',
    'prose-ul:my-4 prose-ol:my-4 prose-li:my-1.5 marker:text-link',
    'prose-a:text-link prose-a:font-medium prose-a:break-words prose-a:underline-offset-2 prose-a:decoration-link/40 hover:prose-a:text-link',
    'prose-strong:text-inherit prose-em:text-inherit prose-code:text-inherit',
    'prose-code:before:content-none prose-code:after:content-none',
    'prose-blockquote:text-inherit prose-blockquote:border-line prose-hr:border-line',
  ].join(' ').freeze
  private_constant :BODY_CLASS

  # The button marks the notification as read and closes the modal at once,
  # the answer updates the list and the badges behind it
  BUTTON_DATA = { turbo_frame: '_top', action: 'click->ui--turbo-modal--component#closeDialog' }.freeze
  private_constant :BUTTON_DATA

  # Sanitize the body and force every link to open in a new browser tab.
  # Without this, links inside the notification modal would replace the
  # current Turbo Frame instead of opening externally.
  # Links pointing to solectrus.de get UTM parameters appended for tracking.
  def safe_body
    fragment = Nokogiri::HTML5.fragment(body)
    fragment.css('a').each do |link|
      link['target'] = '_blank'
      link['rel'] = 'noopener'
      link['href'] = decorate_href(link['href']) if link['href']
    end
    helpers.sanitize(
      fragment.to_html,
      attributes:
        Rails::HTML5::SafeListSanitizer.allowed_attributes + %w[target rel],
    )
  end

  private

  def decorate_href(href)
    uri = URI.parse(href)
    return href unless solectrus_host?(uri.host)

    params = URI.decode_www_form(uri.query.to_s).to_h
    UTM_PARAMS.each { |key, value| params[key] ||= value }
    uri.query = URI.encode_www_form(params)
    uri.to_s
  rescue URI::InvalidURIError
    href
  end

  def solectrus_host?(host)
    return false if host.blank?

    host = host.downcase
    host == SOLECTRUS_DOMAIN || host.end_with?(".#{SOLECTRUS_DOMAIN}")
  end
end
