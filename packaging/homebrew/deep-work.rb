# Prototype cask (not published). For a tap repository AnglGG/homebrew-tap → Casks/deep-work.rb.
# Updates come from Sparkle (`auto_updates true`): brew does not reinstall over them.
cask "deep-work" do
  version "0.2.0-nightly.700,700"
  sha256 "REPLACE_WITH_ZIP_SHA256"

  url "https://github.com/AnglGG/deep-work-releases/releases/download/nightly-#{version.csv.second}/Deep-Work-#{version.csv.first}.zip"
  name "Deep Work"
  desc "Task viewer and focus sessions for one person"
  homepage "https://github.com/AnglGG/deep-work-releases"

  livecheck do
    url "https://github.com/AnglGG/deep-work-releases/releases/download/appcast/appcast.xml"
    strategy :sparkle
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Deep Work.app"

  zap trash: [
    "~/Library/Application Support/Deep Work",
    "~/Library/Preferences/local.angel.deepwork.plist",
  ]
end
