# @label LazyFrame
# @logical_path components/feedback
#
# A Turbo frame that fills itself from a separate request and shows a
# spinner until the response arrives. In the app, `src` names that request.
# The preview gives none, so the spinner stays. With content at hand, the
# frame shows it at once and fetches nothing.
class LazyFrameComponentPreview < ViewComponent::Preview
  # @label Loading
  # @display max_width 640px
  def default
    render Ui::LazyFrame::Component.new(id: 'preview-lazy-frame', class: 'flex h-48 rounded-card bg-surface ring-1 ring-line')
  end

  # @label Content at hand
  # @display max_width 640px
  def content_at_hand
    render Ui::LazyFrame::Component.new(id: 'preview-lazy-frame', class: 'flex h-48 items-center justify-center rounded-card bg-surface ring-1 ring-line')
      .with_content('The chart of the day')
  end
end
