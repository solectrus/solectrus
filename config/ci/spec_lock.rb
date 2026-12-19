# Lets only one spec run at a time use the test services of this machine.
#
# Every checkout shares the Postgres test databases, the InfluxDB buckets and
# the containers behind the fixed ports. Two runs at the same time, for example
# from two worktrees, overwrite each other's data and fail at random. A second
# run waits here until the first one is done.
#
# The system releases the lock when the process ends, also after a crash, so a
# file that stays behind blocks nothing.
module SpecLock
  # Not Dir.tmpdir: TMPDIR can differ between two sessions on one machine, and
  # each would then take a lock of its own.
  PATH = '/tmp/solectrus-specs.lock'.freeze
  private_constant :PATH

  class << self
    def acquire!
      # parallel_tests starts every worker through bin/rspec. The workers belong
      # to one run and have databases of their own, so they must not wait for
      # each other, nor for the bin/ci that started them and holds the lock.
      return if ENV.key?('PARALLEL_TEST_GROUPS')

      # The constant keeps the file open, and with it the lock, until the
      # process ends.
      const_set(:FILE, File.open(PATH, File::RDWR | File::CREAT))
      wait unless FILE.flock(File::LOCK_EX | File::LOCK_NB)

      FILE.truncate(0)
      FILE.write("#{File.basename($PROGRAM_NAME)} in #{Dir.pwd} (PID #{Process.pid})")
      FILE.flush
    end

    private

    def wait
      warn "Waiting for another spec run to finish: #{FILE.read}"
      FILE.flock(File::LOCK_EX)
      FILE.rewind
    end
  end
end
