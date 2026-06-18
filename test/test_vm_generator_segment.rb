require "minitest/autorun"
require "tempfile"
require "bytecode_parser"
require "vm_generator"

# Slice 2: a call-free loop (body is inline primitives, no method call) never
# advances the frame counter, so the fixed-size-segment fence would never fire.
# When --segment-steps is on, the loop's backward jump must emit a work-counter
# bump so each turn counts toward the chunk; when off, the loop is unchanged.
class TestVmGeneratorSegment < Minitest::Test
  # `+` and `<` compile to inline primitive SENDs (no frame), so this loop's
  # body pushes no frame — the bare-loop case the bump targets.
  SRC = "i = 0\nwhile i < 3\n  i = i + 1\nend\nputs i\n".freeze

  # JMP renders structured substeps now; flatten the backward-jump step's
  # substep fields (desc/value/link) into one string so the bump assertions
  # below read the same content the legacy tab-string body carried.
  def backward_jmp_body(segment_steps)
    Tempfile.create(["loop", ".rb"]) do |f|
      f.write(SRC)
      f.flush
      irep = BytecodeParser.new(f.path).parse
      frames = VmGenerator.new(irep, segment_steps: segment_steps).generate_data[:frames]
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
    assert_includes body, "=Step_accumulator + {{NOTES_ROWCOUNT:",
      "a segmented build must bank this loop turn's steps into Step_accumulator on the back-edge"
    assert_includes body, "→ Step counter cell",
      "the bank step must link to the Step_accumulator cell"
    assert_includes body, "Loop back",
      "the existing clear-notes rewind step must remain"
  end

  def test_no_bump_when_segmentation_off
    body = backward_jmp_body(0)
    refute_includes body, "Step_accumulator",
      "without --segment-steps the loop back-edge must be byte-identical to before (no bank)"
    assert_includes body, "Loop back"
  end

  RECUR = "def fact(n)\n  if n <= 1\n    1\n  else\n    n * fact(n - 1)\n  end\nend\nputs fact(3)\n".freeze

  def all_substeps_blob(src, segment_steps)
    Tempfile.create(["recur", ".rb"]) do |f|
      f.write(src)
      f.flush
      irep = BytecodeParser.new(f.path).parse
      frames = VmGenerator.new(irep, segment_steps: segment_steps).generate_data[:frames]
      frames.flat_map { |fr| fr[:steps] }
            .flat_map { |s| Array(s[:substeps]) }
            .map { |r| [r["desc"], r["value"], r["link"]].join("\t") }
            .join("\n")
    end
  end

  # Recursion banking: a segmented build must snapshot the counter at the SEND
  # (for the _prep bank) and bank the returning call's notes at RETURN, so the
  # step count stays monotonic across calls.
  def test_send_snapshot_and_return_bank_emitted_when_segmented
    blob = all_substeps_blob(RECUR, 3)
    assert_includes blob, "Snapshot the step counter",
      "a segmented build must snapshot Step_accumulator at the SEND that pushes a frame"
    assert_includes blob, "Add the returning call's notes",
      "a segmented build must bank the returning call's notes before the RETURN clear"
  end

  def test_no_recursion_banking_when_segmentation_off
    blob = all_substeps_blob(RECUR, 0)
    refute_includes blob, "Step_accumulator",
      "without --segment-steps a recursion build must carry no step-counter banking"
    refute_includes blob, "Snapshot the step counter"
    refute_includes blob, "Add the returning call's notes"
  end
end
