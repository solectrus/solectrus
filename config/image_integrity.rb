# Loaded by config/boot.rb before Rails and its initializers. The Docker image
# starts only with the application files its build signed.
#
# Runs before Bundler. A required gem activates its newest installed version,
# which can differ from Gemfile.lock and stop Bundler. So no JSON here.
require 'digest'
require 'openssl'

class ImageIntegrity
  class Invalid < StandardError; end

  # The public key of the release. It lives in the code that checks the files,
  # not in one of the files it checks. docker/sign_image.rb accepts only the
  # private key that matches it.
  PUBLIC_KEY = <<~PEM.freeze
    -----BEGIN PUBLIC KEY-----
    MCowBQYDK2VwAyEAPcaoMwNl/+tmhfzm6rW7eJUbXkuetv5onJ6c1RmoGgM=
    -----END PUBLIC KEY-----
  PEM
  public_constant :PUBLIC_KEY

  PATHS = %w[.bundle .ruby-version app bin config config.ru db docker Gemfile Gemfile.lock lib public Rakefile vendor].freeze
  MANIFEST = '.image-manifest'.freeze
  SIGNATURE = '.image-manifest.sig'.freeze
  private_constant :PATHS, :MANIFEST, :SIGNATURE

  def initialize(root, public_key = PUBLIC_KEY)
    @root = Pathname.new(root)
    @public_key = public_key
  end

  # The build writes the manifest of its files and the signature of the
  # release key (see docker/sign_image.rb).
  def sign!(private_key)
    signed_manifest = manifest
    @root.join(MANIFEST).write(signed_manifest)
    @root.join(SIGNATURE).binwrite(private_key.sign(nil, signed_manifest))
  end

  def verify!
    signed_manifest = @root.join(MANIFEST).binread
    signature = @root.join(SIGNATURE).binread
    key = OpenSSL::PKey.read(@public_key)
    raise Invalid, 'Invalid manifest signature' unless key.verify(nil, signature, signed_manifest)
    raise Invalid, 'Application files differ from the signed image' unless manifest == signed_manifest
  rescue Errno::ENOENT, Errno::EACCES, OpenSSL::PKey::PKeyError => e
    raise Invalid, "Missing or unreadable image integrity data: #{e.message}"
  end

  # The signer and the verifier enumerate the same files, so extra code counts
  # as a change too. Mutable application data (log, tmp, storage) is excluded.
  # One line per file, its name dumped, so no name can span two lines.
  def manifest
    files.map do |path|
      raise Invalid, "Symlink in application code: #{path.relative_path_from(@root)}" if path.symlink?

      "#{Digest::SHA256.file(path).hexdigest}  #{path.relative_path_from(@root).to_s.dump}\n"
    end.join
  end

  private

  def files
    entries = PATHS.flat_map do |name|
      path = @root.join(name)
      path.directory? && !path.symlink? ? path.glob('**/*', File::FNM_DOTMATCH) : path
    end
    entries.select { |path| path.symlink? || path.file? }.sort
  end
end
