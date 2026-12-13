// 芯逻辑自检：直接跑 app.html 里的公式函数
const fs = require('fs');
const path = require('path');

let src = fs.readFileSync(path.join(__dirname, 'app.html'), 'utf8');
const m = src.match(/<script>([\s\S]*?)<\/script>/);
if (!m) { console.log('找不到 <script> 块'); process.exit(1); }
src = m[1].replace(/^\uFEFF/, '');
src = src.replace(/document\.addEventListener\('DOMContentLoaded', init\);?/, '');

const fn = new Function('window', 'document', 'localStorage', 'navigator',
  src + '\nreturn {mitigation,effArmor,totalArmor,currentEff,pickedSum,S,K,clamp,ctrlOf};');
const mod = fn(
  { addEventListener() { } },
  { querySelector() { return null; }, querySelectorAll() { return []; }, addEventListener() { } },
  { getItem() { return null; }, setItem() { } },
  {}
);

let pass = 0, fail = 0;
function eq(name, got, want, tol) {
  tol = tol === undefined ? 1e-6 : tol;
  const ok = Math.abs(got - want) <= tol;
  console.log((ok ? '  OK   ' : '  FAIL ') + name + '  got=' + got + '  want=' + want);
  ok ? pass++ : fail++;
}

console.log('--- 免伤曲线 ---');
eq('602 护甲 = 50%', mod.mitigation(602), 0.5);
eq('0 护甲 = 0%', mod.mitigation(0), 0);
eq('1204 护甲 = 66.7%', mod.mitigation(1204), 2 / 3, 1e-4);
eq('2000 护甲 = 76.9%', mod.mitigation(2000), 2000 / 2602, 1e-9);
eq('负护甲 -301 → -50%（1.5 倍伤害）', mod.mitigation(-301), -0.5);
eq('承伤 602 护甲 = 0.5×', 1 - mod.mitigation(602), 0.5);
eq('负护甲 -602 → 2 倍伤害', 1 - mod.mitigation(-602), 2);

console.log('--- 穿透（先固定后百分比）---');
eq('500 −100 再 ×60% = 240', mod.effArmor(500, 100, 0.4), 240);
eq('穿透拉满 → 0', mod.effArmor(800, 0, 1), 0);
eq('穿透过量变负', mod.effArmor(300, 400, 0), -100);
eq('760 −100 再 ×70% = 462', mod.effArmor(760, 100, 0.3), 462);

console.log('--- 状态与合成 ---');
mod.S.base = 340; mod.S.gear = 0; mod.S.flat = 0; mod.S.pct = 0; mod.S.picked = {};
eq('默认总护甲 340', mod.totalArmor(), 340);
eq('默认有效护甲 340', mod.currentEff(), 340);
mod.S.gear = 420;
eq('340 + 420 = 760', mod.totalArmor(), 760);
mod.S.flat = 100; mod.S.pct = 30;
eq('穿透后 462', mod.currentEff(), 462);
eq('免伤 43.4%', mod.mitigation(mod.currentEff()) * 100, 43.42, 0.01);

console.log('--- 装备勾选 ---');
mod.S.picked = { thorn: true, glacier: true, cloth: true };
eq('三件勾选合计 = 420+360+90', mod.pickedSum(), 870);
mod.S.picked = {};
eq('取消后为 0', mod.pickedSum(), 0);

console.log('--- 控件上限 ---');
eq('基础护甲上限 2000', mod.ctrlOf('base').max, 2000);
eq('装备护甲上限 1800', mod.ctrlOf('gear').max, 1800);
eq('穿透上限 600', mod.ctrlOf('flat').max, 600);
eq('百分比穿透上限 100', mod.ctrlOf('pct').max, 100);
eq('clamp 生效', mod.clamp(2500, 0, 2000), 2000);

console.log('\n' + pass + ' pass / ' + fail + ' fail');
process.exit(fail ? 1 : 0);
