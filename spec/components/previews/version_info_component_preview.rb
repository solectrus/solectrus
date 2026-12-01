# @label VersionInfo
# @logical_path frame
#
# The latest release comes from the update check. The preview takes it as the
# current version for "up-to-date", so the mark of a new version stays off.
class VersionInfoComponentPreview < ViewComponent::Preview
  # @!group Overview

  # @label up-to-date
  def up_to_date
    render VersionInfo::Component.new(
             current_version: UpdateCheck.latest_version || 'v1.4.0',
             commit_time: Time.parse('2026-11-28T09:12:39+01:00'),
             github_url: 'https://github.com/solectrus/solectrus',
           )
  end

  # @label outdated
  def outdated
    render VersionInfo::Component.new(
             current_version: 'v0.5.4',
             commit_time: Time.parse('2022-02-13T11:28:16+01:00'),
             github_url: 'https://github.com/solectrus/solectrus',
           )
  end

  # @!endgroup
end
