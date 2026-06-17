require "fileutils"
require "tmpdir"

module ExecutorEnv
  EXECUTOR_SCRIPT = File.expand_path("spreadsheet_executor.py", __dir__)
  SOFFICE_CANDIDATES = [
    "/opt/homebrew/bin/soffice",
    "/Applications/LibreOffice.app/Contents/MacOS/soffice",
    "/usr/bin/soffice",
    "/usr/local/bin/soffice",
  ].freeze

  PROFILE_XCU = <<~XCU
    <?xml version="1.0" encoding="UTF-8"?>
    <oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
     <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="OOXMLRecalcMode" oor:op="fuse"><value>0</value></prop></item>
     <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="ODFRecalcMode" oor:op="fuse"><value>0</value></prop></item>
    </oor:items>
  XCU

  module_function

  def find_soffice
    SOFFICE_CANDIDATES.find { |p| File.executable?(p) } || which("soffice")
  end

  def which(name)
    ENV["PATH"].to_s.split(File::PATH_SEPARATOR).each do |dir|
      path = File.join(dir, name)
      return path if File.executable?(path)
    end
    nil
  end

  def ensure_profile(label)
    profile = File.join(Dir.tmpdir, label)
    user_dir = File.join(profile, "user")
    return profile if File.directory?(user_dir)

    FileUtils.mkdir_p(user_dir)
    File.write(File.join(user_dir, "registrymodifications.xcu"), PROFILE_XCU)
    profile
  end
end
