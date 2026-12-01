# @label SummaryStatus
# @logical_path frame
# @display ground canvas
# @display max_width 640px
#
# How many days have a fresh summary, with a button that resets them all. On
# a phone it is a group of its own.
class SummaryStatusComponentPreview < ViewComponent::Preview
  # The summaries of some days are still missing or out of date
  # @label Partly fresh
  def partly_fresh
    render Summary::Status::Component.new(completion_rate: 73.6)
  end

  # Without any summary there is nothing to reset
  # @label No summary
  def none
    render Summary::Status::Component.new(completion_rate: nil)
  end
end
