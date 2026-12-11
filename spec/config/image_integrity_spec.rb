require_relative '../../config/image_integrity'

describe ImageIntegrity do
  subject(:integrity) { described_class.new(root, key.public_to_pem) }

  let(:root) { Pathname.new(Dir.mktmpdir) }
  let(:key) { OpenSSL::PKey.generate_key('ED25519') }

  before do
    root.join('config').mkpath
    root.join('app/services').mkpath
    root.join('app/services/update_check.rb').write('original application code')
    integrity.sign!(key)
  end

  after { root.rmtree }

  it 'accepts the signed files of the build' do
    expect { integrity.verify! }.not_to raise_error
  end

  it 'rejects a replaced application file' do
    root.join('app/services/update_check.rb').write('changed application code')

    expect { integrity.verify! }.to raise_error(described_class::Invalid, /Application files differ/)
  end

  it 'rejects an added initializer' do
    root.join('config/initializers').mkpath
    root.join('config/initializers/unlock.rb').write('injected code')

    expect { integrity.verify! }.to raise_error(described_class::Invalid, /Application files differ/)
  end

  it 'rejects deleted application code' do
    root.join('app/services/update_check.rb').unlink

    expect { integrity.verify! }.to raise_error(described_class::Invalid, /Application files differ/)
  end

  it 'rejects a rewritten manifest without its authentic signature' do
    root.join('app/services/update_check.rb').write('injected code')
    root.join('.image-manifest').write(integrity.manifest)

    expect { integrity.verify! }.to raise_error(described_class::Invalid, /Invalid manifest signature/)
  end

  it 'rejects a manifest signed by another key' do
    root.join('.image-manifest.sig').binwrite(OpenSSL::PKey.generate_key('ED25519').sign(nil, integrity.manifest))

    expect { integrity.verify! }.to raise_error(described_class::Invalid, /Invalid manifest signature/)
  end

  it 'verifies with the release key unless another one is given' do
    expect { described_class.new(root).verify! }.to raise_error(described_class::Invalid, /Invalid manifest signature/)
  end

  it 'rejects a missing manifest' do
    root.join('.image-manifest').unlink

    expect { integrity.verify! }.to raise_error(described_class::Invalid, /Missing or unreadable/)
  end

  it 'allows runtime files outside the application code' do
    root.join('tmp').mkpath
    root.join('tmp/cache').write('runtime cache')
    root.join('log').mkpath
    root.join('log/production.log').write('runtime log')

    expect { integrity.verify! }.not_to raise_error
  end

  it 'rejects a symlink in place of application code' do
    source = root.join('app/services/update_check.rb')
    source.rename(root.join('replacement.rb'))
    source.make_symlink(root.join('replacement.rb'))

    expect { integrity.verify! }.to raise_error(described_class::Invalid, /Symlink in application code/)
  end

  # Every declared path is signed, so a change to any of them stops the boot.
  # A path dropped from the list would let its files change unseen, so each one
  # is covered on its own.
  described_class.const_get(:PATHS).each do |path|
    it "rejects a change under #{path}" do
      target = root.join(path)
      target = target.join('planted.rb') if target.directory?
      target.parent.mkpath
      target.write('original')
      integrity.sign!(key)

      target.write('changed')

      expect { integrity.verify! }.to raise_error(described_class::Invalid, /Application files differ/)
    end
  end
end
