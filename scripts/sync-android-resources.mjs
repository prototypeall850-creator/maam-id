import { cpSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";

const source = new URL("../src-tauri/icons/android/", import.meta.url);
const destination = new URL("../src-tauri/gen/android/app/src/main/res/", import.meta.url);
const configPath = new URL("../src-tauri/tauri.conf.json", import.meta.url);
const gradlePath = new URL("../src-tauri/gen/android/app/build.gradle.kts", import.meta.url);
const { productName } = JSON.parse(readFileSync(configPath, "utf8"));
const appLabel = (productName || "MAAM ID")
  .replaceAll("&", "&amp;")
  .replaceAll("<", "&lt;")
  .replaceAll(">", "&gt;");

// The Android project only exists after `tauri android init`. Fail early with a
// clear message instead of writing icons into a directory nobody will build.
if (!existsSync(destination)) {
  console.error(
    `[android-res] ${destination.pathname} not found. Run "npm run tauri -- android init --ci --skip-targets-install" first.`,
  );
  process.exit(1);
}

cpSync(source, destination, { recursive: true });

const stringsPath = new URL("values/strings.xml", destination);
const strings = readFileSync(stringsPath, "utf8");
const replaceLabels = (xml, label) =>
  xml.replace(
    /(<string name="(?:app_name|main_activity_title)">)[^<]*(<\/string>)/g,
    (_match, openingTag, closingTag) => `${openingTag}"${label}"${closingTag}`,
  );

const defaultStrings = replaceLabels(strings, appLabel);
if (defaultStrings !== strings) {
  writeFileSync(stringsPath, defaultStrings);
}

// There is one Indonesian build, so every locale ships the same label.
for (const dirName of ["values-zh/", "values-in/"]) {
  const dir = new URL(dirName, destination);
  mkdirSync(dir, { recursive: true });
  writeFileSync(new URL("strings.xml", dir), replaceLabels(strings, appLabel));
}

// Keep compileSdk/targetSdk in step with the installed platform. This used to
// be duplicated as an inline python step in the release workflow.
if (existsSync(gradlePath)) {
  const gradle = readFileSync(gradlePath, "utf8");
  const pinned = gradle
    .replace(/\bcompileSdk\s*=\s*\d+/g, "compileSdk = 36")
    .replace(/\btargetSdk\s*=\s*\d+/g, "targetSdk = 36");
  if (pinned !== gradle) {
    writeFileSync(gradlePath, pinned);
  }
}

console.log(`[android-res] launcher label "${productName}" + compileSdk/targetSdk 36`);
