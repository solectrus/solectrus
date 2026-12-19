# The savings of the driving against a combustion car (see Car::Comparison),
# as a bar below the card of the driving. Its tooltip says what the savings
# compare, without numbers, like the badge of the heat pump. It opens the
# comparison page. A phone shows a link in the card in its place, because a
# bar above the timeline of a day looks like one of its lanes.
module Car::PeriodOverview::Driving::Savings
  # The comparison below the card, which opens the comparison page. Without
  # fuel prices, there is no page to open, and the bar is a gray track (see
  # #comparison_bar) whose tooltip says why.
  def comparison
    href = savings_path if report.savings?
    Car::Figure.new(sensor_name: nil, href:, value: comparison_bar, title: t('car_breakdown.savings'), **savings_tooltip)
  end

  # The savings as a link in the card, which a phone shows in the place of
  # the bar. Without a compared distance, the link names the savings
  # alone and the comparison page explains the gaps.
  def savings_list
    return unless driven? && report.savings?

    Car::PeriodOverview::Card::Component::List.new(label: savings_link_label, href: savings_path, sheet_href: savings_path(sheet: 1), phone_only: true)
  end

  private

  def savings_link_label
    return t('.savings') unless amounts

    # A piggy bank and the amount, green or red, like the savings of the heat
    # pump on a phone. It has no word, so a screen reader hears its name.
    tag.span(class: ['font-bold', gain? ? 'text-signal-positive' : 'text-signal-negative']) do
      safe_join([icon('piggy-bank'), tag.span(t('.savings'), class: 'sr-only'), amount(amounts.savings)], ' ')
    end
  end

  # The savings in words. Only a loss has an icon, because it stands out.
  def savings_text(savings)
    return t('.saved', amount: savings) if gain?

    safe_join([icon('circle-exclamation'), t('.extra', amount: savings)], ' ')
  end

  # The comparison of the cars as the comparison page shows it, nil without
  # a compared distance. The amounts come from the cache (see Car::Savings).
  def amounts
    return @amounts if defined?(@amounts)

    @amounts = (Car::Savings.new(report).amounts if report.savings?)
  end

  def savings_path(**)
    helpers.cars_savings_path(timeframe: (timeframe.to_param unless timeframe.all?), car: report.car&.id, **)
  end

  # The costs of both cars and the savings, for a screen reader
  def savings_label
    [[t('.ev'), amounts.car_cost], [t('.combustion'), amounts.combustion_cost], [t('.savings'), amounts.savings]].map { |name, value| "#{name} #{amount(value)}" }.join(', ')
  end

  # The comparison as a bar of the cost of the car and its savings, side by
  # side, so the whole bar is the cost of the combustion car. A loss puts the
  # extra cost beside the cost of the combustion car instead, so the whole
  # bar is the cost of the car. Without a compared distance, the bar is a
  # gray track, and the comparison page tells why. The cost of the car has
  # no label: the savings beside it say what the bar compares, and the
  # comparison page names both costs. The bar has the amounts only with the
  # comparison page, so it is always a link, whose press scales the labels.
  # The car has the green of PV, which is the green of the comparison page
  # in light mode, and in dark mode its darker form (`car-pv-card`), because
  # the green of a dark text glares on a large area.
  def comparison_bar
    return Ui::ShareBar::Component.new(segments: []) unless amounts

    base = gain? ? amounts.car_cost : amounts.combustion_cost
    base_part = Ui::ShareBar::Component::Segment.new(value: [base, 0].max, css: gain? ? 'bg-car-pv-card' : Car::ComparisonFormat::COLORS[:combustion])
    Ui::ShareBar::Component.new(segments: [base_part, savings_segment], label: savings_label, press: true)
  end

  def gain? = !amounts.savings.negative?

  # The savings or the loss, green or red, with its amount as its share of
  # the width beside the cost of a car
  def savings_segment
    savings = amount(amounts.savings.abs)
    Ui::ShareBar::Component::Segment.new(
      value: amounts.savings.abs,
      css: ['px-3 text-body', gain? ? 'bg-signal-positive-soft text-signal-positive-strong' : 'bg-signal-negative-soft text-signal-negative-strong'],
      labels: [savings_text(savings), savings],
    )
  end

  def savings_tooltip
    amounts ? { notes: [t('.savings_note')] } : { notes: [t(".no_savings.#{no_savings_reason}")] }
  end

  # Why the bar is a gray track: no drive, no comparison with fuel prices
  # for the car, or no compared distance, whose gaps the comparison page names
  def no_savings_reason
    if !driven? then :drive
    elsif !report.savings? then :comparison
    else :distance
    end
  end

  # An amount as plain text, for the bar and its label
  def amount(value) = Sensor::ValueFormatter.new(value, unit: Sensor::Registry[:total_costs].unit, precision: amounts.precision).to_s
end
