"""Package the Olivetti PC1 executable and DOS instructions in bin/QUARX.zip."""
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parent.parent
BIN = ROOT / "bin"


def main():
    game = (BIN / "QUARX.COM").read_bytes()
    readme = (ROOT / "README.TXT").read_text(encoding="ascii")
    archive = BIN / "QUARX.zip"
    with ZipFile(archive, "w", compression=ZIP_DEFLATED) as release:
        release.writestr("QUARX.COM", game)
        release.writestr("README.TXT", readme.replace("\n", "\r\n").encode("ascii"))
    print(archive)


if __name__ == "__main__":
    main()
