"""Write guest_shaders.h from the recomp's translations of the game's shaders.

  python find_guest_shaders.py <dir of shader_<microcode>_<modification>.spirv.bin.frag> --inspect <exe> [--table <file>]

The folder comes from the game's --dump_shaders or from translate.cpp, at any one resolution scale: the
fingerprints are the same at all. <exe> is inspect_guest_shaders.cpp, built. --table also writes its input.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

GAME = Path(__file__).resolve().parents[1]

# Microcode hash: name.
COMPOSITES = {
    "E97AA211B556A9B3": "race",
    "30B67D8B86C37587": "depth of field (paint showroom, menu backdrops)",
    "AE3B2E36FCA4958D": "pre-race fly-by",
}

# Microcode hash: (shader on the disc, TimeGain's (c249) place among the float constants the shader uses, how
# many those are). From Media/tracks/*/bin.zip, the shaders whose name starts with ROAD, RDLINE, RDEDG, RDDET,
# SHLDR, HS_RD or TERR_ROAD: road, painted lines, edges and shoulders. All add reflection * TimeGain.w to the
# diffuse light.
ROAD_SURFACES = {
    "6B956AE965F732BB": ("HS_RDBLND_REFLNORM_ANISO_VALPHA_4", 12, 15),
    "050FFE5080A56319": ("RDDET_DIFF_OPAC_NORM_3", 9, 14),
    "2B5205A3C700CD99": ("RDEDG_BLND_DIFF_LOCALSPEC_BUMP_4", 12, 16),
    "785D7D1C11C20DA0": ("RDEDG_BLND_DIFF_OPAC_3", 12, 16),
    "511B7ED1E9C15776": ("RDEDG_BLND_DIFF_SPEC_BUMP_4", 12, 16),
    "2721A94BE9720ED6": ("RDEDG_BLND_DIFF_SPEC_BUMP_5", 13, 17),
    "3F548A3FC8D4D86B": ("RDEDG_BLND_DIFF_SPEC_DECAL_MIX_5", 14, 19),
    "75507DCCCAC50619": ("RDEDG_BLND_DIFF_SPEC_MIX_4", 13, 18),
    "BADA002C009756B0": ("RDEDG_BLND_DIFF_SPEC_OVLY_BLUR_4", 12, 16),
    "96A662D67C446818": ("RDEDG_BLND_DIFF_SPEC_SKID_4", 12, 16),
    "BADF6A20C94F42BB": ("RDEDG_BLND_REFL_NORM_6", 12, 16),
    "FCE68C6381EAC8AD": ("RDEDG_BLND_UV2_REFL_NORM_6", 13, 17),
    "E50938560021C263": ("RDEDG_DIFF_OPAC_2", 9, 13),
    "4128FF9655F98A6D": ("RDEDG_DIFF_OPAC_2_HQ", 10, 13),
    "0CFA25C489724EAA": ("RDEDG_DIFF_SPEC_OPAC_2", 9, 13),
    "09A47204181ACA33": ("RDEDG_OVLY_BLND_DIFF_SPEC_3", 11, 16),
    "55783425A25093E3": ("RDEDG_SHLDR_BLND_DIFF_SPEC_5", 13, 17),
    "38BB332354AB004E": ("RDLINE_BLND_DIFF_OPAC_2", 11, 15),
    "2077A657EDA0103B": ("RDLINE_BLND_DIFF_OPAC_2_HQ", 12, 14),
    "3147C02D72CF57EA": ("RDLINE_BLND_DIFF_SPEC_OPAC_3", 11, 15),
    "49E644093DA8F52F": ("RDLINE_BLND_SPEC_OPAC_3", 11, 15),
    "90EC4E08F0E76DAE": ("RDLINE_BLND_SPEC_OPAC_3_HQ", 12, 15),
    "41DA50639E3120E9": ("RDLINE_BLND_SPEC_OPAC_ALPH_3", 11, 15),
    "B45FDB6F029E956C": ("RDLINE_DIFF_OPAC_2", 9, 13),
    "F826FAF50C72ADC0": ("RDLINE_DIFF_OPAC_2_HQ", 9, 12),
    "719181479E75D490": ("ROAD_2BLND_3", 12, 16),
    "257709BC13B1F380": ("ROAD_2BLND_UV3_3", 12, 16),
    "029D8053EF76C374": ("ROAD_4CLR_BLND_2", 11, 15),
    "5E33CD06E3AF5B04": ("ROAD_BLND_2", 11, 15),
    "B456A6A80C358BE8": ("ROAD_BLND_DIFF_LOCALSPEC_3", 11, 15),
    "E2DECBB50FE1F549": ("ROAD_BLND_DIFF_SPEC_3", 11, 15),
    "0CEB34FDE4574D00": ("ROAD_BLND_DIFF_SPEC_UNLIT_3", 11, 15),
    "F54ECAB765C4EF80": ("ROAD_BLND_NORM_ANI3_4", 10, 14),
    "3659E347F2BC25C4": ("ROAD_BLND_REFL_NORM_4", 10, 13),
    "23820B0944BFEA99": ("ROAD_BLND_REFL_NORM_ANI3_VCLR_4", 10, 13),
    "2AD313C93939CC4E": ("ROAD_BLND_REFL_NORM_NOCUBE_4", 10, 14),
    "247D35089C51E4D1": ("ROAD_DIFF_SPEC_OVLY_2", 10, 15),
    "5201AF5D210D42D7": ("ROAD_DIFF_SPEC_OVLY_DETAILSCALE_2", 9, 14),
    "7A1AD82DFA7556E8": ("SHLDR_4CLR_BLND_MASK_2", 14, 18),
    "1F4ED7E71E9D32BE": ("SHLDR_4CLR_BLND_MASK_HDR_2", 14, 18),
    "C08BC333E9C6B8A3": ("SHLDR_BLND_2", 11, 15),
    "43B2CBBCCEDAC6E5": ("SHLDR_BLND_3", 11, 15),
    "9B441C5A5A765AC3": ("SHLDR_BLND_DIFF_SPEC_VCLR_RNDM_3", 13, 18),
    "AC785C2DA14FB0F4": ("SHLDR_BLND_SKIDSPEC_2", 11, 15),
    "AF3A8C5CC303243E": ("SHLDR_BLND_SKID_SPEC_4", 11, 15),
    "21CE6E592CD9B840": ("SHLDR_BLND_SPEC_2", 9, 13),
    "FD89A6CA0C444D0C": ("SHLDR_BLND_SPEC_2_VCOLOR", 9, 13),
    "22F2AAD7D46B3D62": ("SHLDR_BLND_SPEC_3", 11, 15),
    "D7FF89CBD39E8786": ("SHLDR_BLND_SPEC_5", 11, 16),
    "4267DC196B990989": ("SHLDR_BLND_SPEC_DECAL_NORM_5", 10, 14),
    "3C61360106EAA143": ("SHLDR_BLND_SPEC_DECAL_NORM_NOCUBE_5", 10, 15),
    "EAC5799B122F3E80": ("SHLDR_BLND_SPEC_DECAL_UV2_NORM_5", 10, 15),
    "1DCA4CF10B23ACEE": ("SHLDR_BLND_SPEC_DEPOSIT_5", 11, 15),
    "C9656A1E9EF64D28": ("SHLDR_BLND_SPEC_NORM_4", 10, 14),
    "33AE5A6528F5D1B2": ("SHLDR_BLND_SPEC_NORM_NOCUBE_4", 10, 15),
    "B084B7466AE97F08": ("SHLDR_BLND_SPEC_NORM_NOCUBE_6", 12, 17),
    "6ACA0C3EE112A595": ("SHLDR_BLND_SPEC_NOROTATE_5", 11, 15),
    "B7CFBB66D5BCF976": ("SHLDR_BLND_SPEC_NOROTATE_UV2_5", 11, 15),
    "109357C5816FC0B9": ("SHLDR_BLND_SPEC_VCLR_DUALMIX_4", 12, 17),
    "3B55060C75F1F5B1": ("SHLDR_BLND_UV2_SPEC_2", 9, 13),
    "88E8FEB7C7F3DB10": ("SHLDR_BLND_UV2_SPEC_3", 10, 14),
    "A61C8E704FB1CCDB": ("SHLDR_DIFF_SPEC_1", 9, 13),
    "4BF1AB3CEA368C88": ("SHLDR_DIFF_SPEC_1_HQ", 9, 12),
    "920F0957D6296534": ("SHLDR_DIFF_SPEC_DECAL_4", 10, 15),
    "61BDABDE43ED4AA5": ("SHLDR_DIFF_SPEC_DECAL_MULT_NORM_5", 10, 14),
    "3F62A2D91B640797": ("SHLDR_DIFF_SPEC_DEPOSIT_UV2_5", 10, 14),
    "E7723323FB183E69": ("SHLDR_DIFF_SPEC_MULT_NORM_4", 10, 15),
    "81EC01DFA585FE62": ("SHLDR_DIFF_SPEC_OVLY_VENDOR_2", 9, 14),
    "022FE2FA3F01909B": ("SHLDR_DIFF_SPEC_VCLR_1", 11, 15),
    "DA061553BA683CB0": ("TERR_ROAD_2BLND_3", 11, 15),
}

# In a composite: (scene + bloom) * 2 ^ exposure, without the "+ constant" of the Hable terms.
EXPOSURE = re.compile(r"float _\d+ = exp2\(xe_var_registers\[\d+\]\.\w\);")
EXPOSED = re.compile(r"\n *vec3 (_\d+) = mix\(_\d+, vec3\(0\.0\), equal\(spvNMin\(abs\(xe_var_registers\[\d+\]\.\w{3}\), "
                     r"abs\(xe_var_registers\[\d+\]\.(\w)\2\2\)\), vec3\(0\.0\)\)\);")
# A * x + C * B, whose constant is the first of Hable's two.
HABLE = re.compile(r"\+ xe_uniform_float_constants\.float_constants\[(\d+)\]\.zzz;")
# What starts the events of utils/xenos_spirv.hpp, and its register stores.
FIRST_EVENT = re.compile(r"xe_uniform_float_constants\.float_constants\[|\btexture(?:Grad|Lod)?\(")
REGISTER_STORE = re.compile(r"\n *xe_var_registers\[\d+\](?:\.\w+)? = ([^\n]*)")

HEADER = """#ifndef SRC_GAMES_FM4_GUEST_SHADERS_H_
#define SRC_GAMES_FM4_GUEST_SHADERS_H_

#include <array>
#include <cstdint>

// The game's pixel shaders the add-on edits, by utils/xenos_spirv.hpp's fingerprint. Generated by
// tools/find_guest_shaders.py. Sorted by fingerprint.
namespace fm4 {{

struct Composite {{
  uint64_t fingerprint;
  // The first of Hable's two constants.
  uint32_t constant_index;
  // The register store that holds the exposed scene and bloom.
  uint32_t register_store;
}};

struct RoadSurface {{
  uint64_t fingerprint;
  // TimeGain, whose w scales the sun and sky reflection and nothing else.
  uint32_t constant_index;
}};

constexpr std::array<Composite, {composite_count}> COMPOSITES = {{{{
{composites}
}}}};

constexpr std::array<RoadSurface, {road_count}> ROAD_SURFACES = {{{{
{roads}
}}}};

}}  // namespace fm4

#endif  // SRC_GAMES_FM4_GUEST_SHADERS_H_
"""


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("dump", type=Path)
    parser.add_argument("--inspect", type=Path, required=True)
    parser.add_argument("--table", type=Path)
    parser.add_argument("--bin", type=Path, default=GAME.parents[2] / "bin")
    args = parser.parse_args()
    listing = subprocess.run([str(args.inspect), str(args.dump)], capture_output=True, text=True, check=True).stdout
    owners: dict[str, set[str]] = {}
    composites: dict[str, tuple[int, int, str]] = {}
    roads: dict[str, tuple[int, str]] = {}
    for line in listing.splitlines():
        file, fingerprint, _ = line.split()
        microcode = file.split("_")[1].upper()
        owners.setdefault(fingerprint, set()).add(microcode)
        if microcode not in COMPOSITES and microcode not in ROAD_SURFACES:
            continue
        source = subprocess.run([str(args.bin / "spirv-cross.exe"), "-V", "--version", "450", str(args.dump / file)],
                                capture_output=True, text=True, check=True).stdout
        main_function = source[source.index("void main()"):]
        if microcode in ROAD_SURFACES:
            name, index, count = ROAD_SURFACES[microcode]
            uses = re.findall(rf"float_constants\[{index}\]\.(\w+)", main_function)
            # One vector or three scalar multiply-adds.
            if f"float_constants[{count}];" not in source or uses not in (["www"] * 2, ["w"] * 6):
                sys.exit(f"{file} ({name}): unexpected constants")
            entry = (index, name)
            if roads.setdefault(fingerprint, entry)[0] != index:
                sys.exit(f"{file} ({name}): same fingerprint, other constant")
            continue
        exposure = EXPOSURE.search(main_function)
        exposed = EXPOSED.search(main_function, exposure.end())
        hable = HABLE.search(main_function, exposure.end())
        start = FIRST_EVENT.search(main_function).start()
        stores = [store[1] for store in REGISTER_STORE.finditer(main_function, start)]
        register_store = next(i for i, value in enumerate(stores) if f"{exposed[1]}.x, {exposed[1]}.y, {exposed[1]}.z" in value)
        entry = (int(hable[1]), register_store, COMPOSITES[microcode])
        if composites.setdefault(fingerprint, entry) != entry:
            sys.exit(f"{file}: same fingerprint, other layout")
    for fingerprint in [*composites, *roads]:
        strangers = owners[fingerprint] - COMPOSITES.keys() - ROAD_SURFACES.keys()
        if strangers or fingerprint == "0" * 16:
            sys.exit(f"{fingerprint} isn't unique: {strangers}")
    print(f"{len(composites)} composites, {len(roads)} road surface fingerprints, {len(owners)} fingerprints in all")
    (GAME / "guest_shaders.h").write_text(HEADER.format(
        composite_count=len(composites), road_count=len(roads),
        composites="\n".join(f"    {{.fingerprint = 0x{f}ull, .constant_index = {c}, .register_store = {s}}},  // {n}"
                             for f, (c, s, n) in sorted(composites.items())),
        roads="\n".join(f"    {{.fingerprint = 0x{f}ull, .constant_index = {c}}},  // {n}"
                        for f, (c, n) in sorted(roads.items()))), encoding="utf-8", newline="\n")
    if args.table:
        args.table.write_text("".join(f"C {f} {c} {s}\n" for f, (c, s, _) in composites.items())
                              + "".join(f"R {f} {c}\n" for f, (c, _) in roads.items()), encoding="ascii")


if __name__ == "__main__":
    main()
