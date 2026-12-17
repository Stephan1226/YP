cask "yp" do
  version "0.0.0"
  sha256 :no_check

  url "https://github.com/Stephan1226/YP/releases/download/v#{version}/YP.zip"
  name "YP"
  desc "Your AX Potential Booster: AI coding token usage in the menu bar"
  homepage "https://github.com/Stephan1226/YP"

  app "YP.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args: ["-cr", "{{appdir}}/YP.app"],
        sudo: false
  end

  zap trash: [
    "~/Library/Application Support/YP",
    "~/Library/Preferences/io.github.stephan1226.yp.plist",
    "~/Library/Logs/YP.log",
    "~/Library/Logs/YP.old.log",
    "~/Library/Logs/YP.crash.log",
    "~/Library/Logs/YP.running",
  ]
end
