# The band at the top of the page: a text, a button on the right and, where
# the admin can put it off, an x on the left. The variants under Banner:: fill
# it in, and the layout shows one of them at most.
#
# `button` and `dismiss` take the options of Ui::Button::Component. Without
# `dismiss` the band has no x.
class Banner::Component < ViewComponent::Base
  def initialize(button:, dismiss: nil)
    super()

    @button = button
    @dismiss = dismiss
  end

  attr_reader :button, :dismiss
end
