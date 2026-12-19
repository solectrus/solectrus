# The PV share of a wallbox session as a small ring at the start of its row,
# on a phone and in a list of each kind: the PV share in green and the grid
# share in red, with the percent in the ring. A list of wallbox sessions
# shows the share as a bar on the desktop (see
# ChargingSession::PvShareBar::Component). Without the power splitter, the
# ring has the color of the wallbox and no percent. An offsite session has
# no PV share, so its ring is gray, with the icon of its kind. A red ring
# around an icon looks like a road sign.
class ChargingSession::PvRing::Component < ViewComponent::Base
  # `percent` is the PV share in whole percents, or nil without the power
  # splitter and for an `offsite` session
  def initialize(percent: nil, offsite: false)
    super()
    @percent = percent
    @offsite = offsite
  end

  attr_reader :percent, :offsite

  # What the ring shows, for the tooltip and for a screen reader. The place
  # beside it says the same as the ring of an offsite session.
  def label = (t('splitter.pv_percent', percent:) if percent)

  def html_options
    text = label
    return { aria: { hidden: true } } unless text

    { role: 'img', title: text, aria: { label: text }, data: { controller: 'tooltip' } }
  end

  def offsite_icon = ChargingSession::List::Component::KIND_ICONS['offsite']

  def ring_style
    if offsite
      'background: var(--color-faint)'
    elsif percent
      "background: #{ConicGradient.css([['var(--color-car-pv)', percent], ['var(--color-car-grid)', 100 - percent]])}"
    else
      'background: var(--color-car-wallbox)'
    end
  end
end
