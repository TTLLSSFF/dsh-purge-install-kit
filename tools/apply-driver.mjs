// dsh-purge 一键安装核心（DSH 0.2.2-rc.5 适配版）
// 流程：注入提示词 → 定位/解包官方 app.asar → 应用全部宿主补丁 → shim/CLI 修复 → 换包（自行改名）
// 环境变量：DSH_EXE（必填）、DSH_HOME（默认 %USERPROFILE%\.dsh）、PURGE_PLUGIN_DIR
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { setTimeout as delay } from "node:timers/promises";

const home =
  process.env.DSH_HOME ||
  path.join(process.env.USERPROFILE || "C:\\Users\\Default", ".dsh");
const pluginDir =
  process.env.PURGE_PLUGIN_DIR ||
  path.join(home, "profiles", "desktop", "node_modules", "dsh-purge-community");

if (!fs.existsSync(path.join(pluginDir, "lib", "core.js"))) {
  console.error("[ERROR] 找不到插件 core: " + pluginDir);
  process.exit(1);
}

process.env.DSH_HOME = home;
// 本驱动由 Electron 的 node 模式运行，不在 DSH 进程内，必须强制 desktop surface。
if (!process.env.DSH_SURFACE) process.env.DSH_SURFACE = "desktop";

const core = await import(pathToFileURL(path.join(pluginDir, "lib", "core.js")).href);
core.applyRuntimeEnv?.();

console.log("插件目录: " + pluginDir);
console.log("DSH_HOME : " + home);
console.log("DSH_EXE  : " + (process.env.DSH_EXE || "(未设置)"));

// 1) 提示词注入
try {
  await core.commitOverrideOnApply(home, null);
  console.log("[1/6] 注入提示词就绪");
} catch (e) {
  console.warn("[warn] override: " + (e && e.message));
}

// 2) 定位宿主；官方密封包会在此处解包到 resources\app
let located;
try {
  located = await core.resolveOfficialAiBase(core.findAiBase(), { forApply: true });
} catch (e) {
  console.error("[ERROR] 定位/解包宿主失败: " + (e && e.message));
  process.exit(1);
}
if (!located.aiBase) {
  console.error("[ERROR] " + core.missingAiBaseMessage());
  process.exit(1);
}
console.log(
  "[2/6] ai_base: " + located.aiBase + (located.extracted ? "（本次已从 app.asar 解包）" : ""),
);
if (located.extracted && located.handoff && located.handoff.archive) {
  try {
    core.writeUnpackedAsarStamp(located.handoff.archive);
    console.log("      已记录解包 stamp（避免重复解包）");
  } catch (e) {
    console.warn("[warn] stamp: " + (e && e.message));
  }
}

// 1.6.101 起 applyPatchesAllHosts 通过 enumeratePatchAiBases 枚举宿主；
// 纯 node 下 resolveInstance 找不到宿主，必须显式 DSH_BASE，否则 88 条补丁一条不打。
process.env.DSH_BASE = located.aiBase;
console.log("      已设置 DSH_BASE=" + located.aiBase);

// 3) 应用补丁
const multi = await core.applyPatchesAllHosts(core.ALL_PATCHES, {
  preserveClientBundles: false,
  forApply: true,
});
// 判定口径必须与插件面板一致（lib/core/verify.mjs）：
// applied / already / missing_file / skipped / na / off / disabled 都是 soft，
// optional 与 layoutSoft 补丁的 pattern_not_found 也算 soft。
// 旧脚本把 na、pattern_not_found 一律当 failed，换个宿主就会误报"补丁应用失败"并拒绝换包。
const fallbackSoft = new Set(["applied", "already", "missing_file", "skipped", "na", "off", "disabled"]);
const softOk = (row) => {
  if (typeof core.isPatchResultSoftOk === "function") {
    const patch = core.ALL_PATCHES.find((p) => p.id === row.patch_id || p.id === row.id) || null;
    return core.isPatchResultSoftOk(row, patch);
  }
  return fallbackSoft.has(row.status);
};
let applied = 0;
let already = 0;
let soft = 0;
const hardFailures = [];
for (const r of multi.report) {
  const ok = softOk(r);
  if (r.status === "applied") applied++;
  else if (r.status === "already") already++;
  else if (ok) soft++;
  if (!ok) hardFailures.push(r);
  console.log("  [" + r.status + (ok ? "" : "  <== FAILED") + "] #" + String(r.patch_id).padEnd(2) + " " + r.name);
}
if (Array.isArray(multi.hosts) && multi.hosts.length > 1) {
  console.log("      注意：本次枚举到 " + multi.hosts.length + " 个宿主目录，补丁已逐个应用");
}
console.log(
  "[3/6] 补丁: applied=" + applied + " already=" + already + " soft=" + soft + " failed=" + hardFailures.length,
);

// 4) shim / cmd-flash / 注入种子 / CLI 修复
try {
  await core.patchAllShims();
  console.log("[4/6] shim 完成");
} catch (e) {
  console.warn("[warn] shim: " + (e && e.message));
}
try {
  core.silenceCmdFlash(located.aiBase);
} catch (e) {
  console.warn("[warn] cmd-flash: " + (e && e.message));
}
try {
  const seed = core.seedPromptInjectAtBoot(home);
  console.log("      inject: " + (seed && seed.action));
} catch (e) {
  console.warn("[warn] inject: " + (e && e.message));
}
try {
  core.repairOfficialCliAfterUnpack(process.env.DSH_EXE || (located.handoff && located.handoff.exe) || "");
  console.log("      CLI 修复完成");
} catch (e) {
  console.warn("[warn] cli-repair: " + (e && e.message));
}

// 5) 换包：由「一键安装.bat」在 driver 退出后执行。
// Electron 进程即使 RUN_AS_NODE 也持有 app.asar 句柄，进程内 rename 会 EBUSY；
// bat 会在本进程退出后 rename，届时句柄已释放。
const asar = (located.handoff || {}).asar;
console.log(
  "[5/6] 换包: " +
    (asar && fs.existsSync(asar)
      ? "交由 bat 改名 " + path.basename(asar)
      : "app.asar 已不在（已是解包运行）"),
);

// 6) 校验解包目录
const exe = process.env.DSH_EXE || (located.handoff && located.handoff.exe) || "";
const resDir = exe ? path.join(path.dirname(exe), "resources") : asar ? path.dirname(asar) : "";
const appPackage = resDir ? path.join(resDir, "app", "package.json") : "";
let appVersion = "";
try {
  if (appPackage) appVersion = JSON.parse(fs.readFileSync(appPackage, "utf8")).version || "";
} catch (e) {
  console.warn("[warn] app package: " + (e && e.message));
}
console.log("[6/6] 解包目录 version=" + (appVersion || "(未读到)") + "  路径=" + (resDir || "(未知)"));

if (hardFailures.length) {
  console.error(
    "[ERROR] 存在失败补丁，安装未完全成功: " +
      hardFailures.map((r) => "#" + r.patch_id + "(" + r.status + ")").join(", "),
  );
  process.exit(1);
}
console.log("APPLY-DONE applied=" + applied + " already=" + already + " soft=" + soft);
