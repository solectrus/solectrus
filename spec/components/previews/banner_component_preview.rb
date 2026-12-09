# @label Banner
# @logical_path frame
# @display max_width 100%
class BannerComponentPreview < ViewComponent::Preview
  # @!group Registration

  def unregistered_non_admin
    render Banner::Registration::Component.new registration_status: 'unregistered',
                                               admin: false
  end

  def unregistered_admin
    render Banner::Registration::Component.new registration_status: 'unregistered',
                                               admin: true
  end

  def pending_admin
    render Banner::Registration::Component.new registration_status: 'pending', admin: true
  end

  # @!endgroup

  # @!group Outdated stack

  # The typical case: an InfluxDB without patches, PostgreSQL and Redis on a
  # supported but older line
  def three_components
    render Banner::OutdatedStack::Component.new(
      entries: [
        { component: 'influxdb', version: '2.7.12', reason: 'end_of_life' },
        { component: 'postgresql', version: '16.16', reason: 'upgrade_available' },
        { component: 'redis', version: '7.4.2', reason: 'upgrade_available' },
      ],
      helios: false,
    )
  end

  # The admin missed the hint of HELIOS itself
  # @label With HELIOS
  def with_helios
    render Banner::OutdatedStack::Component.new(
      entries: [
        { component: 'postgresql', version: '17.7', reason: 'upgrade_available' },
        { component: 'redis', version: '8.10.2', reason: 'patch_available' },
      ],
      helios: true,
    )
  end

  # Watchtower does not update HELIOS
  # @label Outdated HELIOS
  def outdated_helios
    render Banner::OutdatedStack::Component.new(
      entries: [{ component: 'helios', version: 'v1.7.0', reason: 'patch_available' }],
      helios: true,
    )
  end

  # @!endgroup
end
