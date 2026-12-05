# The holidays of a price with tiers (#6250), as rules for every
# year (see Price::Holiday). A price of one tier has none, because it does
# not read them.
#
# The form edits the list in two parts: a box for each known holiday, and a
# text of further fixed days, like "24.12., 31.12.". The list holds both, so
# the order of the two does not matter. A further day that is a known
# holiday shows as its box afterwards.
module PriceHolidays
  extend ActiveSupport::Concern

  included do
    validate :validate_holidays

    # After PriceTiers#drop_unused_tiers, which decides the number of tiers
    before_validation { self.holidays = [] unless tiered? }
  end

  class_methods do
    # The holidays of a new price with tiers: the ones of the latest price
    # with tiers of the name, else of the other name, or the nationwide
    # holidays of the country
    def holiday_suggestion(name)
      latest = tiered.order(:starts_at).to_a
      (latest.rfind { it.name == name.to_s } || latest.last)&.holidays || Price::Holiday.default
    end
  end

  # The list of the form: the own one of a price with tiers, otherwise the
  # suggestion for a new one
  def holiday_choice = tiered? ? holidays : Price.holiday_suggestion(name)

  def holidays=(rules)
    super(sort_holidays(Array(rules).compact_blank.uniq))
  end

  # The boxes of the known holidays
  def known_holidays=(rules)
    @known_holidays = Array(rules) & Price::Holiday::RULES
    combine_holidays
  end

  # The further fixed days of the form as text, like "24.12., 31.12.": the
  # ones of #holiday_choice, like the boxes. A text with an invalid day stays
  # as the admin wrote it, so the form shows it again with its error.
  def extra_holidays
    return @extra_holidays_text if @invalid_holidays.present?

    (holiday_choice - Price::Holiday::RULES).map { Price::Holiday.text(it) }.join(', ')
  end

  def extra_holidays=(text)
    @extra_holidays_text = text.to_s
    parts = text.to_s.split(/[\s,;]+/).compact_blank
    @invalid_holidays = parts.reject { Price::Holiday.parse(it) }
    @extra_holidays = parts.filter_map { Price::Holiday.parse(it) }
    combine_holidays
  end

  private

  def extra_rules = holidays - Price::Holiday::RULES

  def combine_holidays
    self.holidays = (@known_holidays || (holidays & Price::Holiday::RULES)) + (@extra_holidays || extra_rules)
  end

  # The known holidays in the order of the year, then the further days
  def sort_holidays(rules)
    rules.sort_by { [Price::Holiday::RULES.index(it) || Price::Holiday::RULES.size, it] }
  end

  # A price of one tier drops its holidays, so the text of the form, which
  # it hides then, cannot fail it
  def validate_holidays
    return unless tiered?

    invalid = @invalid_holidays.presence || holidays.reject { Price::Holiday.valid?(it) }.presence
    errors.add(:holidays, :invalid_days, days: invalid.join(', ')) if invalid
  end
end
