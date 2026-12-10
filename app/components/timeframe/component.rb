class Timeframe::Component < ViewComponent::Base
  # A page that is not a sensor page gives its own addresses as `page`, see
  # TimeframePage::Sensor. The outlook gives its period and its arrows as
  # `outlook`, in the shape of Timeframe::Pager::Component.
  def initialize(timeframe:, outlook: nil, page: nil)
    super()
    @timeframe = timeframe
    @outlook = outlook
    @page = page
  end
  attr_reader :timeframe, :outlook

  def page
    @page ||= TimeframePage::Sensor.new(
      namespace: helpers.controller_namespace,
      sensor_name: helpers.sensor_name,
      params: helpers.selection_params,
    )
  end

  delegate :label_for_all, to: :page

  def outlook_mode?
    outlook.present?
  end

  # The period for the bottom sheet of a tooltip, which repeats it
  # (utils/tooltipSheet.ts). A phone hides this navigation and shows
  # Timeframe::Pager::Component instead, but the sheet reads it here too.
  def period_name
    outlook_mode? ? outlook.dig(:period, :name) : timeframe.localized
  end

  # First and last date of a period whose name does not say them. The
  # navigation leaves them out, the sheet has the room.
  def period_dates
    return if outlook_mode?

    case timeframe.id
    when :days, :week
      "#{l timeframe.beginning.to_date, format: :default} – #{l timeframe.ending.to_date, format: :default}"
    when :months
      "#{l timeframe.beginning.to_date, format: :month} – #{l timeframe.ending.to_date, format: :month}"
    when :years
      "#{timeframe.beginning.year} – #{timeframe.ending.year}"
    end
  end

  # Check if navigation is possible at all
  # - timeframe can be paginated, or
  # - in outlook mode
  def can_navigate?
    timeframe.can_paginate? || outlook_mode?
  end

  # Check if backward navigation is possible
  # - in outlook mode (back to today, or to today and tomorrow), or
  # - previous timeframe exists
  def can_navigate_backward?
    outlook_mode? || timeframe.prev
  end

  # Check if forward navigation is possible
  # In outlook mode, if the outlook has a period after this one.
  # Otherwise, forward navigation into the future is only allowed for:
  # - inverter category sensors (no other sensors support future data)
  # - day timeframe only (not week, month, year, etc.)
  # - and next timeframe exists
  def can_navigate_forward?
    return next_path.present? if outlook_mode?

    if timeframe.next
      true
    else
      timeframe.id == :day && page.outlook?
    end
  end

  def next_path
    return outlook.dig(:arrows, :next) if outlook_mode?

    if timeframe.next
      page.path(timeframe.next)
    elsif page.outlook?
      outlook_path
    end
  end

  def prev_path
    if outlook_mode?
      outlook.dig(:arrows, :prev)
    else
      page.path(timeframe.prev)
    end
  end

  def timeframe_select_path
    TimeframeSelectModal.path(page.path(timeframe)) unless outlook_mode?
  end

  # The arrows lie flush with the edge of the bar on a phone, and the touch
  # target keeps them easy to hit there
  PAGINATE_CLASS = 'px-0 lg:landscape:px-2 touch-target'.freeze
  private_constant :PAGINATE_CLASS

  # A minimum width keeps the arrows in place while one paginates. A longer
  # label grows, so it stays in the middle. The outlook follows the day, so
  # it takes the width of the day.
  LABEL_WIDTHS = { day: 'min-w-72', week: 'min-w-36', month: 'min-w-42', year: 'min-w-16' }.freeze
  private_constant :LABEL_WIDTHS

  def label_classes
    "text-center #{LABEL_WIDTHS[outlook_mode? ? :day : timeframe.id]}"
  end
end
