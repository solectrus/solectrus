# @label ConfirmDialog
# @logical_path components/containers
# @display bare true
#
# The question before an action, in place of the confirm of the browser.
# The layout renders the dialog once, and it stays hidden until an element
# with data-turbo-confirm asks. Its controller then fills in the question and
# the label of the confirm button. The preview renders it with a form that
# asks, so a click on the button opens it. A confirmed answer submits the
# form and reloads the preview.
class ConfirmDialogComponentPreview < ViewComponent::Preview
  # @label Question
  def default
    render_with_template(
      template: 'confirm_dialog_component_preview/question',
      locals: {
        label: 'Make it home',
        icon: 'house',
        style: :secondary,
        data: Ui::ConfirmDialog::Component.data(
          I18n.t('settings.places.make_home_confirm', previous: 'Workshop'),
          button: I18n.t('confirm.make_home'),
        ),
      },
    )
  end

  # An action that removes something has a red confirm button
  # @label Delete
  def destructive
    render_with_template(
      template: 'confirm_dialog_component_preview/question',
      locals: { label: 'Delete', icon: 'trash', style: :danger, data: Ui::ConfirmDialog::Component.delete_data },
    )
  end
end
