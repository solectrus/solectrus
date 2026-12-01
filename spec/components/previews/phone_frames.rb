# Shows scenarios of a preview in the frame of a phone. Each frame loads its
# scenario as a page of its own, so the width of the frame sets the
# breakpoints of the app, not the width of the Lookbook pane. A scenario that a
# frame loads is usually `@hidden` and `@display bare true`.
#
#   include PhoneFrames
#
#   def phones
#     phone_frames('Default' => phone_frame(:phone), 'Unread' => phone_frame(:phone, variant: 'unread'))
#   end
module PhoneFrames
  # The screen of a current phone in CSS pixels
  SIZE = { width: 390, height: 844 }.freeze
  public_constant :SIZE

  # The frames, a hash of label => path of the scenario with its parameters
  def phone_frames(frames, size: SIZE)
    render_with_template(template: 'shared/phone_frames', locals: { frames:, size: })
  end

  # The path of a scenario of this preview, with its parameters
  def phone_frame(scenario, **params)
    { path: "#{self.class.preview_name}/#{scenario}", params: }
  end
end
