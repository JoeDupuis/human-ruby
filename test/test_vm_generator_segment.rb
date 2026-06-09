require "minitest/autorun"
require "tempfile"
require "bytecode_parser"
require "vm_generator"

# Slice 2: a call-free loop (body is inline primitives, no method call) never
# advances the frame counter, so the fixed-size-segment fence would never fire.
# When --segment-frames is on, the loop's backward jump must emit a work-counter
# bump so each turn counts toward the chunk; when off, the loop is unchanged.
class TestVmGeneratorSegment < Minitest::Test
  # `+` and `<` compile to inline primitive SENDs (no frame), so this loop's
  # body pushes no frame — the bare-loop case the bump targets.
  SRC = "i = 0\nwhile i < 3\n  i = i + 1\nend\nputs i\n".freeze

  # JMP renders structured substeps now; flatten the backward-jump step's
  # substep fields (desc/value/link) into one string so the bump assertions
  # below read the same content the legacy tab-string body carried.
  def backward_jmp_body(segment_frames)
    Tempfile.create(["loop", ".rb"]) do |f|
      f.write(SRC)
      f.flush
      irep = BytecodeParser.new(f.path).parse
      frames = VmGenerator.new(irep, segment_frames: segment_frames).generate_data[:frames]
      main = frames.find { |fr| fr[:name] == "main" }
      jmp = main[:steps].find do |s|
        s[:op] == "JMP" && Array(s[:substeps]).any? { |r| r["desc"].to_s.include?("Loop back") }
      end
      refute_nil jmp, "expected a backward JMP (loop back) in main"
      jmp[:substeps].map { |r| [r["desc"], r["value"], r["link"]].join("\t") }.join("\n")
    end
  end

  def test_bump_emitted_when_segmented
    body = backward_jmp_body(2)
    assert_includes body, "Set NextFrameId",
      "a segmented build must bump the work counter on the loop back-edge"
    assert_includes body, "=CallStack_next_frame_id + 1",
      "the bump must advance the monotonic counter by one"
    assert_includes body, "Loop back",
      "the existing clear-notes rewind step must remain"
  end

  def test_no_bump_when_segmentation_off
    body = backward_jmp_body(0)
    refute_includes body, "NextFrameId",
      "without --segment-frames the loop back-edge must be byte-identical to before (no bump)"
    assert_includes body, "Loop back"
  end
end
