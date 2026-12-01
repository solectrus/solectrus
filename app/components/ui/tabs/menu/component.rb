# A tab of the sub navigation that opens a menu instead of leading somewhere.
# It looks like every other tab, plus the caret that says so. Only the current
# tab has a menu to open, so it always wears the look of the current tab.
class Ui::Tabs::Menu::Component < ViewComponent::Base
  include Ui::Tabs::Look

  def initialize(name:, items:, abbreviate:)
    super()
    @name = name
    @items = items
    @current = true
    @abbreviate = abbreviate
  end

  attr_reader :items

  def menu_classes
    'absolute z-20 right-0 origin-top-right mt-2 py-1 w-max rounded-control ' \
      'shadow-lg bg-raised ring-1 ring-line ' \
      'max-sm:hidden overflow-hidden normal-case tracking-normal text-callout ' \
      'text-fg-secondary'
  end

  # `uppercase` again, because a button does not inherit the text-transform of
  # the nav: the browser resets it on form controls. `cursor-pointer` for the
  # same reason, because a button is not a link. `relative` carries the caret,
  # which hangs in the padding of the pill.
  #
  # The button fills its wrapper as a flex item, not with `w-full`: a button
  # with a width in percent adds no minimum width to its grid column, which
  # then is too narrow for the label in bold.
  def button_classes
    (css_classes - %w[lg:landscape:flex-initial]) +
      %w[relative lg:landscape:uppercase select-none cursor-pointer]
  end

  # An entry that answers a different question than the ones above it is set
  # off by a line, and by the air above its own text.
  def entry_classes(item)
    [
      'block py-3 px-4 text-left',
      *Ui::MenuItem::Component.menu_classes(item[:current]),
      (
        if item[:separator_before]
          'border-t border-line pt-4'
        end
      ),
    ]
  end
end
