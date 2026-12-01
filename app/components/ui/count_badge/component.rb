# The count of new entries in a small red circle, like the unread
# notifications on an icon or in a cell. It renders nothing for zero.
# `size: :small` fits the corner of an icon, `:medium` a cell of a grouped
# list, `:large` the corner of the large icon of a Ui::Message.
#
#   = render Ui::CountBadge::Component.new(count: 3, class: 'absolute top-1 right-1')
class Ui::CountBadge::Component < ViewComponent::Base
  SIZES = {
    small: 'h-4 min-w-4 px-1 text-caption',
    medium: 'h-5 min-w-5 px-1.5 text-caption',
    large: 'h-7 min-w-7 px-2 text-callout',
  }.freeze
  private_constant :SIZES

  def initialize(count:, size: :small, **html_options)
    super()
    @count = count.to_i
    @size = size
    @html_options = html_options
  end

  # The classes of a badge of `size`, for a caller that cannot render the
  # component, like an entry of a dropdown (see Ui::MenuItem)
  def self.classes(size = :small) = ['flex items-center justify-center rounded-full bg-danger font-bold text-on-danger tabular-nums', SIZES[size]]

  def render? = @count.positive?

  def call
    tag.span(
      @count,
      **@html_options,
      class: [*self.class.classes(@size), @html_options[:class]],
    )
  end
end
