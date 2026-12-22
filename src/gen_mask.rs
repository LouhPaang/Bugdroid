#!/usr/bin/env rustc -O
//! 从官方 logo 位图生成 bugdroid 的游程编码掩码。
//!
//! 步骤：裁包围盒 -> 800 宽灰度覆盖率 -> 左右镜像对称 -> 降到 400 宽二值化 -> RLE
//!
//! 纯 Rust 标准库，零依赖、零网络、不需要 Cargo：
//!     rustc -O --edition 2021 src/gen_mask.rs -o gen_mask
//!     ./gen_mask --logo src/android-logo.png --out src/mask.rle
//!
//! 官方 logo 位图不随源码分发，请自行放置。运行时渲染器仍是纯 sh + awk，
//! 本程序只在「重新生成掩码」时用到。

use std::env;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process;

// 原图 2192x1233 上的包围盒（由边缘扫描得出）
const MINX: usize = 576;
const MINY: usize = 16;
const MAXX: usize = 1598;
const MAXY: usize = 1222;
const BBOX_W: usize = MAXX - MINX + 1; // 1023
const BBOX_H: usize = MAXY - MINY + 1; // 1207

const HW: usize = 800; // 中间灰度覆盖率宽度
const MW: usize = 400; // 最终掩码宽度（HW 的一半）

fn die(msg: &str, code: i32) -> ! {
	eprintln!("gen_mask: {}", msg);
	process::exit(code);
}

// ---------- 参数 ----------

struct Args {
	logo: String,
	out: String,
}

fn parse_args() -> Args {
	let mut logo = String::from("src/android-logo.png");
	let mut out = String::from("src/mask.rle");
	let mut it = env::args().skip(1);
	while let Some(a) = it.next() {
		let val = |name: &str, inline: Option<String>, it: &mut dyn Iterator<Item = String>| -> String {
			match inline {
				Some(v) => v,
				None => match it.next() {
					Some(v) => v,
					None => die(&format!("{} 需要一个路径参数", name), 2),
				},
			}
		};
		match a.as_str() {
			"-h" | "--help" => {
				println!(
					"用法: gen_mask [--logo android-logo.png] [--out mask.rle]\n\
					 官方 logo 位图 -> bugdroid 游程掩码（纯 Rust，零依赖）"
				);
				process::exit(0);
			}
			"--logo" => logo = val("--logo", None, &mut it),
			"--out" => out = val("--out", None, &mut it),
			_ if a.starts_with("--logo=") => logo = a["--logo=".len()..].to_string(),
			_ if a.starts_with("--out=") => out = a["--out=".len()..].to_string(),
			_ => die(&format!("未知参数 '{}'（用 --help 查看用法）", a), 2),
		}
	}
	if logo.is_empty() {
		die("--logo 需要一个路径参数", 2);
	}
	if out.is_empty() {
		die("--out 需要一个路径参数", 2);
	}
	Args { logo, out }
}

// ---------- CRC32 / Adler32 ----------

fn crc32(data: &[u8]) -> u32 {
	let mut c: u32 = 0xffff_ffff;
	for &b in data {
		c ^= b as u32;
		for _ in 0..8 {
			c = if c & 1 != 0 { (c >> 1) ^ 0xedb8_8320 } else { c >> 1 };
		}
	}
	c ^ 0xffff_ffff
}

fn adler32(data: &[u8]) -> u32 {
	let mut a: u32 = 1;
	let mut b: u32 = 0;
	for &x in data {
		a = (a + x as u32) % 65521;
		b = (b + a) % 65521;
	}
	(b << 16) | a
}

// ---------- DEFLATE (RFC 1951) ----------

struct Bits<'a> {
	d: &'a [u8],
	p: usize,
	bit: u32,
}

impl<'a> Bits<'a> {
	fn new(d: &'a [u8]) -> Self {
		Bits { d, p: 0, bit: 0 }
	}
	fn bit(&mut self) -> Result<u32, String> {
		if self.p >= self.d.len() {
			return Err("DEFLATE 数据意外结束".into());
		}
		let v = (self.d[self.p] >> self.bit) & 1;
		self.bit += 1;
		if self.bit == 8 {
			self.bit = 0;
			self.p += 1;
		}
		Ok(v as u32)
	}
	fn take(&mut self, n: u32) -> Result<u32, String> {
		let mut v = 0u32;
		for i in 0..n {
			v |= self.bit()? << i;
		}
		Ok(v)
	}
	fn align(&mut self) {
		if self.bit != 0 {
			self.bit = 0;
			self.p += 1;
		}
	}
	fn bytes(&mut self, n: usize) -> Result<Vec<u8>, String> {
		self.align();
		if self.p + n > self.d.len() {
			return Err("DEFLATE 存储块超出数据末尾".into());
		}
		let v = self.d[self.p..self.p + n].to_vec();
		self.p += n;
		Ok(v)
	}
}

struct Huff {
	counts: [usize; 16],
	first_code: [i32; 16],
	first_symbol: [usize; 16],
	symbols: Vec<u16>,
}

impl Huff {
	fn new(lengths: &[u8]) -> Result<Huff, String> {
		let mut h = Huff {
			counts: [0; 16],
			first_code: [0; 16],
			first_symbol: [0; 16],
			symbols: Vec::new(),
		};
		for &l in lengths {
			if l > 15 {
				return Err("Huffman 码长超过 15".into());
			}
			h.counts[l as usize] += 1;
		}
		h.counts[0] = 0; // 码长 0 = 未使用
		let mut code: i32 = 0;
		let mut symbol = 0usize;
		for len in 1..16 {
			code = (code + h.counts[len - 1] as i32) << 1;
			h.first_code[len] = code;
			h.first_symbol[len] = symbol;
			symbol += h.counts[len];
		}
		h.symbols = vec![0u16; lengths.len()];
		let mut next = h.first_symbol;
		for (sym, &l) in lengths.iter().enumerate() {
			if l != 0 {
				h.symbols[next[l as usize]] = sym as u16;
				next[l as usize] += 1;
			}
		}
		Ok(h)
	}

	fn decode(&self, b: &mut Bits) -> Result<u16, String> {
		let mut code: i32 = 0;
		for len in 1..16 {
			code = (code << 1) | b.bit()? as i32;
			let n = code - self.first_code[len];
			if n >= 0 && n < self.counts[len] as i32 {
				return Ok(self.symbols[self.first_symbol[len] + n as usize]);
			}
		}
		Err("DEFLATE Huffman 码无效".into())
	}
}

const LEN_BASE: [usize; 29] = [
	3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115,
	131, 163, 195, 227, 258,
];
const LEN_EXTRA: [u32; 29] = [
	0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
];
const DIST_BASE: [usize; 30] = [
	1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537,
	2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
];
const DIST_EXTRA: [u32; 30] = [
	0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12,
	13, 13,
];
const CLEN_ORDER: [usize; 19] = [
	16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
];

fn build_dynamic(b: &mut Bits) -> Result<(Huff, Huff), String> {
	let hlit = b.take(5)? as usize + 257;
	let hdist = b.take(5)? as usize + 1;
	let hclen = b.take(4)? as usize + 4;
	let mut clen = vec![0u8; 19];
	for i in 0..hclen {
		clen[CLEN_ORDER[i]] = b.take(3)? as u8;
	}
	let clh = Huff::new(&clen)?;
	let mut lengths = Vec::with_capacity(hlit + hdist);
	while lengths.len() < hlit + hdist {
		let s = clh.decode(b)? as usize;
		match s {
			0..=15 => lengths.push(s as u8),
			16 => {
				if lengths.is_empty() {
					return Err("DEFLATE 重复码 16 没有前一个码长".into());
				}
				let last = *lengths.last().unwrap();
				let n = 3 + b.take(2)? as usize;
				for _ in 0..n {
					lengths.push(last);
				}
			}
			17 => {
				let n = 3 + b.take(3)? as usize;
				for _ in 0..n {
					lengths.push(0);
				}
			}
			18 => {
				let n = 11 + b.take(7)? as usize;
				for _ in 0..n {
					lengths.push(0);
				}
			}
			_ => return Err("DEFLATE 码长符号非法".into()),
		}
		if lengths.len() > hlit + hdist {
			return Err("DEFLATE 码长表过长".into());
		}
	}
	let lit = Huff::new(&lengths[..hlit])?;
	let mut dl = lengths[hlit..].to_vec();
	if dl.iter().all(|&l| l == 0) {
		dl = vec![0u8, 1]; // RFC 允许没有距离码时给一个占位
	}
	let dist = Huff::new(&dl)?;
	Ok((lit, dist))
}

fn fixed_tables() -> (Huff, Huff) {
	let mut l = vec![0u8; 288];
	for i in 0..144 {
		l[i] = 8;
	}
	for i in 144..256 {
		l[i] = 9;
	}
	for i in 256..280 {
		l[i] = 7;
	}
	for i in 280..288 {
		l[i] = 8;
	}
	(Huff::new(&l).unwrap(), Huff::new(&vec![5u8; 30]).unwrap())
}

fn inflate(zlib: &[u8]) -> Result<Vec<u8>, String> {
	if zlib.len() < 6 {
		return Err("zlib 流过短".into());
	}
	let cmf = zlib[0];
	let flg = zlib[1];
	if cmf & 0x0f != 8 || (cmf >> 4) > 7 || ((cmf as u32) * 256 + flg as u32) % 31 != 0 {
		return Err("zlib 头无效".into());
	}
	if flg & 0x20 != 0 {
		return Err("不支持预设字典的 zlib 流".into());
	}
	let mut b = Bits::new(&zlib[2..zlib.len() - 4]);
	let mut out: Vec<u8> = Vec::new();
	loop {
		let last = b.take(1)?;
		let ty = b.take(2)?;
		let (lit, dist) = match ty {
			0 => {
				b.align(); // stored 块头之后必须对齐到字节边界
				let len = b.take(16)? as usize;
				let nlen = b.take(16)? as usize;
				if len != (!nlen & 0xffff) {
					return Err("DEFLATE 存储块长度校验失败".into());
				}
				let chunk = b.bytes(len)?;
				out.extend_from_slice(&chunk);
				if last == 1 {
					break;
				}
				continue;
			}
			1 => fixed_tables(),
			2 => build_dynamic(&mut b)?,
			_ => return Err("DEFLATE 保留块类型".into()),
		};
		loop {
			let s = lit.decode(&mut b)? as usize;
			if s < 256 {
				out.push(s as u8);
			} else if s == 256 {
				break;
			} else if s < 286 {
				let li = s - 257;
				let len = LEN_BASE[li] + b.take(LEN_EXTRA[li])? as usize;
				let ds = dist.decode(&mut b)? as usize;
				if ds >= 30 {
					return Err("DEFLATE 距离符号非法".into());
				}
				let distance = DIST_BASE[ds] + b.take(DIST_EXTRA[ds])? as usize;
				if distance == 0 || distance > out.len() {
					return Err("DEFLATE 距离超出已输出数据".into());
				}
				for _ in 0..len {
					let v = out[out.len() - distance];
					out.push(v);
				}
			} else {
				return Err("DEFLATE 长度符号非法".into());
			}
		}
		if last == 1 {
			break;
		}
	}
	let want = u32::from_be_bytes([
		zlib[zlib.len() - 4],
		zlib[zlib.len() - 3],
		zlib[zlib.len() - 2],
		zlib[zlib.len() - 1],
	]);
	if adler32(&out) != want {
		return Err("zlib Adler-32 校验失败".into());
	}
	Ok(out)
}

// ---------- PNG 解码（8 位、非隔行、颜色类型 0/2/3/4/6） ----------

struct Image {
	w: usize,
	h: usize,
	rgb: Vec<u8>, // 行优先，每像素 3 字节
}

fn be32(d: &[u8]) -> u32 {
	u32::from_be_bytes([d[0], d[1], d[2], d[3]])
}

fn paeth(a: u8, b: u8, c: u8) -> u8 {
	let p = a as i32 + b as i32 - c as i32;
	let pa = (p - a as i32).abs();
	let pb = (p - b as i32).abs();
	let pc = (p - c as i32).abs();
	if pa <= pb && pa <= pc {
		a
	} else if pb <= pc {
		b
	} else {
		c
	}
}

fn decode_png(path: &Path) -> Result<Image, String> {
	let d = fs::read(path).map_err(|e| format!("读取位图失败 {}: {}", path.display(), e))?;
	let sig = [0x89u8, b'P', b'N', b'G', b'\r', b'\n', 0x1a, b'\n'];
	if d.len() < 8 || d[..8] != sig {
		return Err("不是 PNG 文件（签名不符）".into());
	}
	let mut pos = 8usize;
	let mut ihdr: Option<(u32, u32, u8, u8, u8, u8, u8)> = None;
	let mut plte: Vec<u8> = Vec::new();
	let mut idat: Vec<u8> = Vec::new();
	let mut seen_iend = false;
	while pos + 8 <= d.len() {
		let len = be32(&d[pos..pos + 4]) as usize;
		let ty = &d[pos + 4..pos + 8];
		if pos + 12 + len > d.len() {
			return Err("PNG chunk 被截断".into());
		}
		let data = &d[pos + 8..pos + 8 + len];
		let crc = be32(&d[pos + 8 + len..pos + 12 + len]);
		let mut chk = Vec::with_capacity(4 + len);
		chk.extend_from_slice(ty);
		chk.extend_from_slice(data);
		if crc32(&chk) != crc {
			return Err(format!(
				"PNG chunk {} CRC 校验失败",
				String::from_utf8_lossy(ty)
			));
		}
		match ty {
			b"IHDR" => {
				if len != 13 {
					return Err("IHDR 长度不是 13".into());
				}
				ihdr = Some((
					be32(&data[0..4]),
					be32(&data[4..8]),
					data[8],
					data[9],
					data[10],
					data[11],
					data[12],
				));
			}
			b"PLTE" => plte = data.to_vec(),
			b"IDAT" => idat.extend_from_slice(data),
			b"IEND" => {
				seen_iend = true;
				break;
			}
			_ => {} // tRNS、gAMA 等一律忽略：与 Pillow convert('RGB') 一样丢透明度
		}
		pos += 12 + len;
	}
	if !seen_iend {
		return Err("PNG 缺少 IEND".into());
	}
	let (w, h, depth, ctype, compression, filter, interlace) =
		ihdr.ok_or_else(|| "PNG 缺少 IHDR".to_string())?;
	if w == 0 || h == 0 {
		return Err("PNG 宽高为 0".into());
	}
	let depth = depth as usize;
	if ![1usize, 2, 4, 8].contains(&depth) {
		return Err(format!("只支持 1/2/4/8 位位深的 PNG，收到 {} 位", depth));
	}
	if compression != 0 || filter != 0 {
		return Err("PNG 压缩/滤波方法不为 0".into());
	}
	if interlace != 0 {
		return Err("不支持 Adam7 隔行 PNG，请先转成非隔行".into());
	}
	let channels: usize = match ctype {
		0 => 1, // 灰度
		2 => 3, // RGB
		3 => 1, // 调色板
		4 => 2, // 灰度 + alpha
		6 => 4, // RGBA
		_ => return Err(format!("不支持的 PNG 颜色类型 {}", ctype)),
	};
	if depth < 8 && ctype != 0 && ctype != 3 {
		return Err(format!("{} 位位深只支持灰度/调色板 PNG", depth));
	}
	if ctype == 3 && plte.is_empty() {
		return Err("调色板 PNG 缺少 PLTE".into());
	}
	let w = w as usize;
	let h = h as usize;
	// 每行字节数；bpp 是反滤波时「左边同色像素」的字节距离（最小 1）
	let stride = (w.checked_mul(channels).ok_or("PNG 宽度过大")?
		.checked_mul(depth).ok_or("PNG 宽度过大")? + 7) / 8;
	let bpp = ((channels * depth + 7) / 8).max(1);
	let raw = inflate(&idat)?;
	if raw.len() < h * (stride + 1) {
		return Err("PNG 像素数据不足（IDAT 太短）".into());
	}
	let mut prev = vec![0u8; stride];
	let mut cur = vec![0u8; stride];
	let mut rgb = Vec::with_capacity(w * h * 3);
	let mut p = 0usize;
	for _y in 0..h {
		let ft = raw[p];
		p += 1;
		if ft > 4 {
			return Err(format!("PNG 行滤波器类型非法: {}", ft));
		}
		for i in 0..stride {
			let x = raw[p + i];
			let a = if i >= bpp { cur[i - bpp] } else { 0 };
			let b = prev[i];
			let c = if i >= bpp { prev[i - bpp] } else { 0 };
			cur[i] = match ft {
				0 => x,
				1 => x.wrapping_add(a),
				2 => x.wrapping_add(b),
				3 => x.wrapping_add(((a as u16 + b as u16) / 2) as u8),
				_ => x.wrapping_add(paeth(a, b, c)),
			};
		}
		p += stride;
		for x in 0..w {
			let (r, g, bl) = if depth < 8 {
				// 一个字节打包多个样本，高位在前（PNG 规范）
				let per_byte = 8 / depth;
				let byte = cur[x / per_byte];
				let shift = 8 - depth - (x % per_byte) * depth;
				let v = ((byte >> shift) as usize) & ((1 << depth) - 1);
				match ctype {
					0 => {
						let max = (1 << depth) - 1;
						// Pillow 把低位深灰度线性展开到 0..255
						let gray = ((v * 255 + max / 2) / max) as u8;
						(gray, gray, gray)
					}
					3 => {
						let idx = v * 3;
						if idx + 2 >= plte.len() {
							return Err("调色板索引越界".into());
						}
						(plte[idx], plte[idx + 1], plte[idx + 2])
					}
					_ => unreachable!(),
				}
			} else {
				match ctype {
					0 | 4 => (cur[x * channels], cur[x * channels], cur[x * channels]),
					2 | 6 => (
						cur[x * channels],
						cur[x * channels + 1],
						cur[x * channels + 2],
					),
					3 => {
						let idx = cur[x] as usize * 3;
						if idx + 2 >= plte.len() {
							return Err("调色板索引越界".into());
						}
						(plte[idx], plte[idx + 1], plte[idx + 2])
					}
					_ => unreachable!(),
				}
			};
			rgb.push(r);
			rgb.push(g);
			rgb.push(bl);
		}
		std::mem::swap(&mut prev, &mut cur);
	}
	Ok(Image { w, h, rgb })
}

// ---------- 采样 -> 对称化 -> 二值化 -> RLE ----------

// Python round() 是 ties-to-even；这里用整数运算精确实现，避免浮点舍入分歧。
fn py_round_div(num: usize, den: usize) -> usize {
	let q = num / den;
	let r = num % den;
	let twice = r * 2;
	if twice > den || (twice == den && q % 2 == 1) {
		q + 1
	} else {
		q
	}
}

fn generate(im: &Image) -> Result<(Vec<String>, usize), String> {
	if im.w < MAXX || im.h < MAXY {
		return Err(format!(
			"位图尺寸 {}x{} 小于包围盒所需的 {}x{}，包围盒常量需要重新扫描",
			im.w, im.h, MAXX, MAXY
		));
	}
	let hh = py_round_div(HW * BBOX_H, BBOX_W);
	let mh = py_round_div(MW * BBOX_H, BBOX_W);
	if hh != 2 * mh || HW != 2 * MW {
		return Err(format!("降采样倍率被改坏: hh={} mh={} HW={} MW={}", hh, mh, HW, MW));
	}
	let bw = BBOX_W as f64;
	let bh = BBOX_H as f64;
	let mut cov = vec![0f64; HW * hh]; // cov[x][y] -> cov[x * hh + y]
	for y in 0..hh {
		let sy0 = y as f64 * bh / hh as f64;
		let sy1 = (y + 1) as f64 * bh / hh as f64;
		for x in 0..HW {
			let sx0 = x as f64 * bw / HW as f64;
			let sx1 = (x + 1) as f64 * bw / HW as f64;
			let mut hit = 0usize;
			let mut tot = 0usize;
			let yy0 = sy0 as usize;
			let yy1 = (sy1 + 0.999) as usize;
			let xx0 = sx0 as usize;
			let xx1 = (sx1 + 0.999) as usize;
			for yy in yy0..yy1 {
				let py = MINY + yy.min(BBOX_H - 1);
				for xx in xx0..xx1 {
					let px = MINX + xx.min(BBOX_W - 1);
					tot += 1;
					let o = (py * im.w + px) * 3;
					let (r, g, b) = (im.rgb[o], im.rgb[o + 1], im.rgb[o + 2]);
					if !(r > 235 && g > 235 && b > 235) {
						hit += 1;
					}
				}
			}
			cov[x * hh + y] = if tot > 0 { hit as f64 / tot as f64 } else { 0.0 };
		}
	}
	// 左右镜像对称化：logo 本身对称，平均掉位图误差（右侧读取的是原 cov）
	let mut sym = vec![0f64; HW * hh];
	for x in 0..HW {
		for y in 0..hh {
			sym[x * hh + y] = (cov[x * hh + y] + cov[(HW - 1 - x) * hh + y]) / 2.0;
		}
	}
	let cov = sym;
	let mut lines: Vec<String> = Vec::with_capacity(mh);
	let mut runs_total = 0usize;
	let mut row = vec![false; MW];
	for y in 0..mh {
		// 严格的 2x2 合并，加法顺序与旧生成器一致
		for x in 0..MW {
			row[x] = (cov[(2 * x) * hh + 2 * y]
				+ cov[(2 * x + 1) * hh + 2 * y]
				+ cov[(2 * x) * hh + 2 * y + 1]
				+ cov[(2 * x + 1) * hh + 2 * y + 1])
				/ 4.0
				> 0.5;
		}
		let mut runs: Vec<String> = Vec::new();
		let mut i = 0usize;
		while i < MW {
			if row[i] {
				let s = i;
				while i < MW && row[i] {
					i += 1;
				}
				runs.push(format!("{}-{}", s, i));
			} else {
				i += 1;
			}
		}
		runs_total += runs.len();
		lines.push(runs.join(" ")); // 空行保留，渲染器按行号对齐
	}

	// 写出前自检：行数、左右对称、非空、游程落在 [0, MW) 且不重叠
	if lines.len() != mh {
		return Err(format!("行数不对: {} != {}", lines.len(), mh));
	}
	for (y, line) in lines.iter().enumerate() {
		let mut prev: i64 = -1;
		let mut parsed: Vec<(usize, usize)> = Vec::new();
		for tok in line.split_whitespace() {
			let (a, b) = tok
				.split_once('-')
				.ok_or_else(|| format!("第 {} 行游程 '{}' 非法", y + 1, tok))?;
			let a: usize = a.parse().map_err(|_| format!("第 {} 行游程非法", y + 1))?;
			let b: usize = b.parse().map_err(|_| format!("第 {} 行游程非法", y + 1))?;
			if !(a < b && b <= MW && (a as i64) > prev) {
				return Err(format!("第 {} 行游程 {} 越界或重叠", y + 1, tok));
			}
			prev = b as i64;
			parsed.push((a, b));
		}
		let mirror: Vec<String> = parsed
			.iter()
			.rev()
			.map(|&(a, b)| format!("{}-{}", MW - b, MW - a))
			.collect();
		if line != &mirror.join(" ") {
			return Err(format!("第 {} 行不对称", y + 1));
		}
	}
	if lines.iter().all(|l| l.is_empty()) {
		return Err("掩码全空，位图或包围盒有误".into());
	}
	Ok((lines, runs_total))
}

// ---------- 原子写入 ----------

fn write_mask(out: &str, lines: &[String], mh: usize, runs: usize) -> Result<(), String> {
	let path = PathBuf::from(out);
	let parent = path.parent().unwrap_or_else(|| Path::new("."));
	fs::create_dir_all(parent).map_err(|e| format!("无法创建目录 {}: {}", parent.display(), e))?;
	let tmp = parent.join(format!(".mask-{}", process::id()));
	let mut body = format!("# bugdroid mask {}x{} (run-length, x0-x1 per run)\n", MW, mh);
	body.push_str(&lines.join("\n"));
	body.push('\n');
	let result = (|| -> Result<(), String> {
		let mut f = fs::File::create(&tmp)
			.map_err(|e| format!("无法创建临时文件 {}: {}", tmp.display(), e))?;
		f.write_all(body.as_bytes())
			.map_err(|e| format!("写入失败: {}", e))?;
		f.sync_all().map_err(|e| format!("刷盘失败: {}", e))?;
		drop(f);
		fs::rename(&tmp, &path)
			.map_err(|e| format!("无法原子替换 {}: {}", path.display(), e))?;
		Ok(())
	})();
	if result.is_err() {
		let _ = fs::remove_file(&tmp);
	}
	result?;
	let bytes = fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
	println!(
		"wrote {} ({}x{}, {} runs, {} bytes)",
		path.display(),
		MW,
		mh,
		runs,
		bytes
	);
	Ok(())
}

fn main() {
	let args = parse_args();
	let im = decode_png(Path::new(&args.logo)).unwrap_or_else(|e| die(&e, 1));
	let (lines, runs) = generate(&im).unwrap_or_else(|e| die(&e, 1));
	let mh = lines.len();
	if let Err(e) = write_mask(&args.out, &lines, mh, runs) {
		die(&e, 1);
	}
}
