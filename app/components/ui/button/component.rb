# A link, a button or a submit button with a label, an icon or both.
#
# `type` picks the element: `:link` (link_to), `:button` (button_to, a form
# of its own, like a delete), `:submit` (a submit button of the form around
# it) or `:plain` (a button without a form, for a Stimulus action). `style`
# picks the look:
#
# - `:primary`: the accent fill, for the one main action of a view. With an
#   icon alone it is a circle, like the save button in the head of a sheet.
# - `:secondary`: an underlined text, or a bare icon that grows on hover
# - `:link`: a text link in the accent color
# - `:danger`: a red text with an icon, for an action that removes something
# - `:chart`: a small round button beside a chart, like the zoom
# - `:control`: a gray button in the head of a list, with the height and the
#   colors of the dropdown beside it, like the map of the places
# - `:quiet`: a gray text whose ground shows on hover, like the title of a chart
# - `:tertiary`: no look of its own
#
# `size: :large` makes a primary button as wide as its container and taller,
# for the last action of a page on a phone. A large danger button is a red
# line of its own on a phone, like the card of a cell, for a delete below
# the fields, and stays a red text on a wide screen. Every other option goes to the
# element, like `data:`, `method:` or `title:`. Its `class:` stands before the
# classes of the look.
#
#   = render Ui::Button::Component.new(href: login_path, label: 'Log in')
#   = render Ui::Button::Component.new(type: :submit, icon: 'trash', style: :secondary, title: 'Delete')
#   = render Ui::Button::Component.new(type: :button, href: dismiss_path, label: 'Dismiss all', icon: 'xmark', style: :danger)
class Ui::Button::Component < ViewComponent::Base
  HELPERS = { link: :link_to, button: :button_to, submit: :button_tag, plain: :plain_button }.freeze
  private_constant :HELPERS

  BASE_CLASS =
    'relative inline-flex items-center gap-2 cursor-pointer touch-target disabled:cursor-default'.freeze
  private_constant :BASE_CLASS

  # The looks, each for a label (with or without an icon) and for an icon alone
  LOOKS = {
    primary: {
      label: 'justify-center rounded-control bg-accent px-4 py-2 font-medium text-on-accent shadow-sm hover:bg-accent-strong focus-ring click-animation',
      icon: 'size-9 justify-center rounded-full bg-accent text-on-accent shadow-sm hover:bg-accent-strong focus-ring click-animation',
    },
    secondary: {
      label: 'underline underline-offset-4 rounded-sm focus-ring',
      icon: 'justify-center hover:scale-125 transition-transform rounded-control focus-ring click-animation',
    },
    danger: {
      label: 'rounded-sm text-signal-negative underline-offset-4 lg:hover:underline max-lg:active:opacity-60 focus-ring',
      icon: 'justify-center rounded-control text-signal-negative max-lg:active:opacity-60 focus-ring',
    },
    chart: {
      label: 'h-8 rounded-full border border-line bg-fill px-3 text-callout font-medium text-fg-secondary hover:bg-fill-strong focus-ring',
      icon: 'size-8 justify-center rounded-full border border-line bg-fill text-callout text-fg-secondary hover:bg-fill-strong focus-ring',
    },
    control: {
      label: "h-9 rounded-control px-3 focus-ring click-animation #{Ui::Dropdown::Component.button_class(:default)}",
      icon: "size-9 shrink-0 justify-center rounded-control focus-ring click-animation #{Ui::Dropdown::Component.button_class(:default)}",
    },
    quiet: {
      label: "rounded-control px-2 py-2 text-callout font-medium text-fg-secondary focus-ring #{Ui::Dropdown::Component.button_class(:plain)}",
      icon: "size-9 justify-center rounded-control text-fg-secondary focus-ring #{Ui::Dropdown::Component.button_class(:plain)}",
    },
    tertiary: { label: '', icon: '' },
  }.freeze
  private_constant :LOOKS

  # A button as wide as its container, for the last action of a page
  LARGE_CLASSES = {
    primary: 'h-12 w-full rounded-tile text-headline font-semibold',
    danger: 'max-lg:w-full max-lg:justify-center max-lg:ui-card max-lg:py-3 max-lg:text-headline max-lg:active:bg-fill-strong',
  }.freeze
  private_constant :LARGE_CLASSES

  # The classes of a button, for a caller that builds its own element, like
  # a button with two icons that swap (see Breakdown::House::Component)
  def self.classes(style: :primary, icon_only: false, size: :default)
    [BASE_CLASS, look(style, icon_only:), (LARGE_CLASSES[style] if size == :large)]
  end

  # The look alone, for an element that is no button but stands among them,
  # like an info icon beside the zoom of a chart
  def self.look(style, icon_only: false) = LOOKS[style][icon_only ? :icon : :label]

  def initialize(href: nil, label: nil, icon: nil, type: :link, style: :primary, size: :default, **html_options) # rubocop:disable Metrics/ParameterLists
    super()

    if label.nil? && icon.nil?
      # simplecov:disable
      raise ArgumentError, 'You must provide either a label or an icon (or both)'
      # simplecov:enable
    end

    @href = href
    @label = label
    @icon = icon
    @tag_helper = HELPERS.fetch(type) do
      # simplecov:disable
      raise ArgumentError, 'Type must be :link, :button, :submit or :plain'
      # simplecov:enable
    end
    LOOKS.fetch(style) do
      # simplecov:disable
      raise ArgumentError, "Style must be one of #{LOOKS.keys.join(', ')}"
      # simplecov:enable
    end
    @style = style
    @size = size
    @html_options = html_options
  end

  def call
    classes = self.class.classes(style: @style, icon_only: @label.nil?, size: @size)
    __send__(@tag_helper, @href, @html_options.merge(class: [@html_options[:class], *classes])) do
      safe_join([(icon(@icon, class: icon_class) if @icon), (tag.span(@label) if @label)].compact)
    end
  end

  private

  def plain_button(_href, options, &)
    button_tag(options.merge(type: 'button'), &)
  end

  # A bare secondary icon is large, as the trash icon of a form on the desktop
  def icon_class
    'w-8' if @label.nil? && @style == :secondary
  end
end
