module HumanRuby
  module VmSentinels
    # `exit "stdin"`/`exit "extension"` raise TypeError in MRI, so a numeric
    # string is the only value a correct program can land in Exit_code via
    # `exit N`; these non-numeric literals are unambiguous pause sentinels.
    STDIN_REQUEST = "stdin".freeze
    EXTENSION_REQUEST = "extension".freeze
    # Fixed-size-segment fence sentinel. The frame-budget fence has the worker
    # paste this into Exit_code, save, and submit; the host checkpoints, clears
    # Exit_code, advances Segment_base_fid, and re-dispatches the next segment.
    # Like the pause sentinels it's non-numeric, so no real `exit N` collides.
    SEGMENT_BOUNDARY = "segment".freeze

    # Process exit code mirrors the program's: 0 by default or `exit N`'s arg.
    # The pause sentinels are signal values, not real exits — treat as 0.
    def exit_code_for(value)
      return 0 if value.nil? || value == ""
      return 0 if [STDIN_REQUEST, EXTENSION_REQUEST, SEGMENT_BOUNDARY].include?(value.to_s)
      int = Integer(value.to_s, exception: false)
      return 0 unless int
      int & 0xff
    end
  end
end
