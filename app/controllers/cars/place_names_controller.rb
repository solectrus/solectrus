# The name of a place without an address, as plain text for the tooltip of a
# drive on the timeline of a day (see Car::DayTimeline::DriveEvents). The
# hover over the drive is the request of the user, so Nominatim gives the
# address here, like for the tooltip of a place on the map (see
# Cars::PlaceTooltipsController). Without an answer, the text is empty.
class Cars::PlaceNamesController < ApplicationController
  include Cars::PageGate

  def show
    render plain: Place.find(params.expect(:place)).geocode!.display_name.to_s
  end
end
