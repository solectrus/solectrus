# The icon of a place at the start of its row: home as a house on indigo, a
# place with a name as a pin, and a place without a name as a pale pin. No
# place, like for a car on the road, has a pale pin too. The pill of a car
# in the live view has a small `round` icon (see Car::LiveCard::Component).
class Place::Icon::Component < ViewComponent::Base
  def initialize(place:, round: false)
    super()
    @place = place
    @round = round
  end

  def call
    tag.span(helpers.icon(@place&.home? ? 'house' : 'location-dot'), class: classes, aria: { hidden: true })
  end

  private

  def classes
    class_names(
      'flex shrink-0 items-center justify-center text-on-sensor',
      @round ? 'size-7 rounded-full text-caption' : 'size-8 rounded-control text-callout',
      if @place&.home? then 'bg-accent'
      elsif @place&.name then 'bg-neutral-soft'
      else 'bg-neutral-soft/60'
      end,
    )
  end
end
