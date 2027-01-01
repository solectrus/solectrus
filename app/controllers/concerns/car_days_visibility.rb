# What the current user sees of the days of the cars that only the admin sees
# (see Car::AdminOnlyDays). Each page that shows a car asks here, so the rule
# and the login come together in one place. The navigation and the titles keep
# the timeframe of the address.
module CarDaysVisibility
  extend ActiveSupport::Concern

  included do
    private

    # The timeframe of the data of the cars: for a visitor, it ends with the
    # latest public day
    helper_method def visible_car_timeframe(timeframe)
      admin? ? timeframe : Car::AdminOnlyDays.public_timeframe(timeframe)
    end

    # Whether a visitor sees nothing of the timeframe, like today or a week
    # that starts today
    helper_method def car_days_hidden?(timeframe)
      !admin? && Car::AdminOnlyDays.hide?(timeframe)
    end

    # Whether the data of a visitor ends before the timeframe does, which a
    # lock tells
    helper_method def car_days_left_out?(timeframe)
      !car_days_hidden?(timeframe) && visible_car_timeframe(timeframe).effective_ending_date < timeframe.effective_ending_date
    end
  end
end
