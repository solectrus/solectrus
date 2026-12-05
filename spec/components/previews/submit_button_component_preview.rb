# @label SubmitButton
# @logical_path components/actions
#
# The last row of a form: the button that saves it, and the one that deletes
# the record when there is one. The save button stays dimmed until a field
# changes, so the preview puts it in a form with changes.
class SubmitButtonComponentPreview < ViewComponent::Preview
  # @label Save
  # @display max_width 640px
  def default
    form
  end

  # @label Save and delete
  # @display max_width 640px
  def with_delete
    form(delete_path: '#')
  end

  private

  def form(delete_path: nil)
    render_with_template(template: 'submit_button_component_preview/form', locals: { delete_path: })
  end
end
