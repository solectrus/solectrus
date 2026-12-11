# BuildKit mounts the private release key for this command alone. Neither the
# key nor its path is written into an image layer or build argument.
require_relative '../config/image_integrity'

key = OpenSSL::PKey.read(File.read(ARGV.first))
abort 'Image signing key does not match the release public key' unless key.public_to_pem == ImageIntegrity::PUBLIC_KEY

ImageIntegrity.new(File.expand_path('..', __dir__)).sign!(key)
