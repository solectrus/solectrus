# The save button of a form on the desktop, which the form-dirty controller
# enables once a field changes: a button with a check mark and its label, in
# a row of its own at the right edge. While the form has no changes, the row
# stays in place, dimmed and inactive. `pinned: true` puts the row at the
# bottom of a form that fills its column (see FormPageHelper#page_form_class),
# and at the bottom of the screen while the form reaches below it. A phone
# has the save button in the title bar instead (see Ui::TitleBar::Component).
# The label is "Save" unless the form saves in another way.
#
# With a delete_path a delete button joins it: on the desktop a trash icon at
# the left edge, far from the save button, on a phone a red line of its own
# below the fields. It submits the same form as a DELETE to that path, so on
# a page it replaces the page in the history as a save does (see
# FormPageHelper).
class Ui::SubmitButton::Component < ViewComponent::Base
  # The attributes of every save button, here, in the title bar and in the
  # head of a sheet: disabled from the start, until the form-dirty
  # controller of the form finds a change. A button outside the form names it
  # by its id, `form`. The key carries dashes, so Slim writes it as Rails does.
  def self.save_attributes(form: nil)
    { form:, disabled: true, data: { 'form-dirty-submit': true } }.compact
  end

  # The primary Ui::Button::Component, dimmed while disabled
  SAVE_CLASS =
    'peer order-last justify-center transition duration-200 ' \
    'disabled:pointer-events-none disabled:opacity-40 disabled:shadow-none'.freeze
  private_constant :SAVE_CLASS

  def initialize(label: nil, delete_path: nil, pinned: false)
    super()
    @label = label
    @pinned = pinned
    @delete_path = delete_path
  end

  attr_reader :delete_path

  # A pinned row keeps its distance to the fields as padding, and covers the
  # fields that scroll below it
  def row_class
    @pinned ? 'lg:mt-auto lg:sticky lg:bottom-0 lg:z-1 lg:bg-page lg:pt-6 lg:pb-2' : 'mt-6'
  end

  def label
    @label || t('ui.save')
  end

  def delete_options
    { formaction: delete_path, formmethod: :delete, formnovalidate: true, 'aria-label': t('ui.delete') }
  end
end
