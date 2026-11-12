{
  lib,
  fetchPypi,
  fetchurl,
  python3Packages,
  sleuthkit,
  autoconf,
  automake,
  libtool,
  pkg-config,
}:

let
  libregfPython = python3Packages.buildPythonPackage rec {
    pname = "libregf-python";
    version = "20260526";
    pyproject = true;

    src = fetchPypi {
      pname = "libregf_python";
      inherit version;
      hash = "sha256-JTvkgjWxn6WPBYstiA9BxpAGIrHscg8JzABNWHxeOGs=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libregf";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libbdePython = python3Packages.buildPythonPackage rec {
    pname = "libbde-python";
    version = "20260916";
    pyproject = true;

    src = fetchPypi {
      pname = "libbde_python";
      inherit version;
      hash = "sha256-axBs1kq0lg4QsUwbLA8opOmSqgtZQeQo0Bi802QI75k=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libbde";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libcaesPython = python3Packages.buildPythonPackage rec {
    pname = "libcaes-python";
    version = "20261028";
    pyproject = true;

    src = fetchPypi {
      pname = "libcaes_python";
      inherit version;
      hash = "sha256-OCWy5s8eyjszJ64R5IW5xUwpGQUqhbAByjv486G4xwE=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libcaes";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libcregPython = python3Packages.buildPythonPackage rec {
    pname = "libcreg-python";
    version = "20260523";
    pyproject = true;

    src = fetchPypi {
      pname = "libcreg_python";
      inherit version;
      hash = "sha256-5SMuJdP0QdXh5l5jipy2NCC6A6uhZbx1S61YlT3Unyk=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libcreg";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libesedbPython = python3Packages.buildPythonPackage rec {
    pname = "libesedb-python";
    version = "20260704";
    pyproject = true;

    src = fetchPypi {
      pname = "libesedb_python";
      inherit version;
      hash = "sha256-K5ZHdQL4/H3dE5q7a6xCg0/f06bIENmtCKI9Ug8FsIY=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libesedb";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libevtPython = python3Packages.buildPythonPackage rec {
    pname = "libevt-python";
    version = "20260705";
    pyproject = true;

    src = fetchPypi {
      pname = "libevt_python";
      inherit version;
      hash = "sha256-QTvCCMMqjhXoGeYvUyRT8YSWuvcO2JrFJdy107e21xo=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libevt";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libevtxPython = python3Packages.buildPythonPackage rec {
    pname = "libevtx-python";
    version = "20260705";
    pyproject = true;

    src = fetchPypi {
      pname = "libevtx_python";
      inherit version;
      hash = "sha256-GVBmnnGa7BI29ECAUh86PD+meax74l+HU/2o4FGmGRY=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libevtx";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libewfPython = python3Packages.buildPythonPackage rec {
    pname = "libewf-python";
    version = "20260924";
    pyproject = true;

    src = fetchPypi {
      pname = "libewf_python";
      inherit version;
      hash = "sha256-cvZ7e8uAmHZitQbZpyglr+etB+h8DX372w0YejKt1nE=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libewf";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfcryptoPython = python3Packages.buildPythonPackage rec {
    pname = "libfcrypto-python";
    version = "20260521";
    pyproject = true;

    src = fetchPypi {
      pname = "libfcrypto_python";
      inherit version;
      hash = "sha256-dZj62Om/efvQuSAtmBro18FKIPlE94r9cmJCiCWB4qU=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfcrypto";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfsapfsPython = python3Packages.buildPythonPackage rec {
    pname = "libfsapfs-python";
    version = "20261030";
    pyproject = true;

    src = fetchPypi {
      pname = "libfsapfs_python";
      inherit version;
      hash = "sha256-QiwsX+RXvChZ7+ONlFCoAZKZZMm6hOFatfwWrcKbSxY=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfsapfs";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfsextPython = python3Packages.buildPythonPackage rec {
    pname = "libfsext-python";
    version = "20260821";
    pyproject = true;

    src = fetchPypi {
      pname = "libfsext_python";
      inherit version;
      hash = "sha256-uiI3TbqsZrGFKloCjD3udp2/vkV0jo5wX0CgG9hqfMM=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfsext";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfsfatPython = python3Packages.buildPythonPackage rec {
    pname = "libfsfat-python";
    version = "20260826";
    pyproject = true;

    src = fetchPypi {
      pname = "libfsfat_python";
      inherit version;
      hash = "sha256-pjHPHrJamp95tA9qnZsyXaqvGbUfg6enEQTHea/HARk=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfsfat";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfshfsPython = python3Packages.buildPythonPackage rec {
    pname = "libfshfs-python";
    version = "20260922";
    pyproject = true;

    src = fetchPypi {
      pname = "libfshfs_python";
      inherit version;
      hash = "sha256-i4aGx5SmIm5kbQSnja1Kk6myfwmY8V6NVJY5RowUB5g=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfshfs";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfsntfsPython = python3Packages.buildPythonPackage rec {
    pname = "libfsntfs-python";
    version = "20260827";
    pyproject = true;

    src = fetchPypi {
      pname = "libfsntfs_python";
      inherit version;
      hash = "sha256-FgPJyEIVfqlj4UkxLJP0/gEfhAqO2z90RvA+5f7yHso=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfsntfs";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfsxfsPython = python3Packages.buildPythonPackage rec {
    pname = "libfsxfs-python";
    version = "20260901";
    pyproject = true;

    src = fetchPypi {
      pname = "libfsxfs_python";
      inherit version;
      hash = "sha256-n8hihDzbnoPPh06zuLDRppQS4pOWfoRxxBo4yjbNkwk=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfsxfs";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfvdePython = python3Packages.buildPythonPackage rec {
    pname = "libfvde-python";
    version = "20260923";
    pyproject = true;

    src = fetchPypi {
      pname = "libfvde_python";
      inherit version;
      hash = "sha256-5ECxiYoGS+MqXDv0jrHEGOP+h325ExEJnLt6TUgoYyA=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfvde";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfwntPython = python3Packages.buildPythonPackage rec {
    pname = "libfwnt-python";
    version = "20260602";
    pyproject = true;

    src = fetchPypi {
      pname = "libfwnt_python";
      inherit version;
      hash = "sha256-+SWV5g2qre1N59eA0lg1EXbZUnDkS0BWFvmg5sryZaQ=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfwnt";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libfwsiPython = python3Packages.buildPythonPackage rec {
    pname = "libfwsi-python";
    version = "20260522";
    pyproject = true;

    src = fetchPypi {
      pname = "libfwsi_python";
      inherit version;
      hash = "sha256-8fsgmfNUgOLwA/8gQjNx17bblpH6/UAYYUHwM3whPsg=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libfwsi";
      license = lib.licenses.lgpl3Plus;
    };
  };

  liblnkPython = python3Packages.buildPythonPackage rec {
    pname = "liblnk-python";
    version = "20260525";
    pyproject = true;

    src = fetchPypi {
      pname = "liblnk_python";
      inherit version;
      hash = "sha256-NXII83nT7UagfZ8Lj17NspaBKEU6z9XU6Xvnle5qahI=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for liblnk";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libluksdePython = python3Packages.buildPythonPackage rec {
    pname = "libluksde-python";
    version = "20260902";
    pyproject = true;

    src = fetchPypi {
      pname = "libluksde_python";
      inherit version;
      hash = "sha256-hXqRbopAl0+STl2AdRFdyfgxK+zHsD6a2gbB+6PQVU8=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libluksde";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libmodiPython = python3Packages.buildPythonPackage rec {
    pname = "libmodi-python";
    version = "20260902";
    pyproject = true;

    src = fetchPypi {
      pname = "libmodi_python";
      inherit version;
      hash = "sha256-Pk9Q3wnJ4EUQwcXbrRx3gT3aS8y0caxAFyO2MKnliRU=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libmodi";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libmsiecfPython = python3Packages.buildPythonPackage rec {
    pname = "libmsiecf-python";
    version = "20260525";
    pyproject = true;

    src = fetchPypi {
      pname = "libmsiecf_python";
      inherit version;
      hash = "sha256-wKY9Qweuvqg2jX144E2Nkqm1XulFv60g2omOSuYiUF0=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libmsiecf";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libolecfPython = python3Packages.buildPythonPackage rec {
    pname = "libolecf-python";
    version = "20260526";
    pyproject = true;

    src = fetchPypi {
      pname = "libolecf_python";
      inherit version;
      hash = "sha256-2Os1qxZWVYrDPQBJWy0aCsuFGyWPGh/ZaLAymGnYrno=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libolecf";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libphdiPython = python3Packages.buildPythonPackage rec {
    pname = "libphdi-python";
    version = "20260902";
    pyproject = true;

    src = fetchPypi {
      pname = "libphdi_python";
      inherit version;
      hash = "sha256-CBuyRyvVCjhU/QqpHFIzLNJV7NFnboGHvPtBbDYQ4GY=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libphdi";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libqcowPython = python3Packages.buildPythonPackage rec {
    pname = "libqcow-python";
    version = "20260703";
    pyproject = true;

    src = fetchPypi {
      pname = "libqcow_python";
      inherit version;
      hash = "sha256-6/AlbHMxgBa8KJ9VRA+C/hQRuhdPYyFEpyQLD11gJ2I=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libqcow";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libsccaPython = python3Packages.buildPythonPackage rec {
    pname = "libscca-python";
    version = "20260527";
    pyproject = true;

    src = fetchPypi {
      pname = "libscca_python";
      inherit version;
      hash = "sha256-7U0Hz/vVmNa3sz+7D3g1rtSAZnuQGcT7o1YqS9Usa3Y=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libscca";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libsigscanPython = python3Packages.buildPythonPackage rec {
    pname = "libsigscan-python";
    version = "20260902";
    pyproject = true;

    src = fetchPypi {
      pname = "libsigscan_python";
      inherit version;
      hash = "sha256-65z5mAYlc66BOUHdsO8LLzFctZAl7zLR6RHdBoLDqK8=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libsigscan";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libsmdevPython = python3Packages.buildPythonPackage rec {
    pname = "libsmdev-python";
    version = "20260902";
    pyproject = true;

    src = fetchPypi {
      pname = "libsmdev_python";
      inherit version;
      hash = "sha256-DH/ct+zfUqTFZqqXl5bE/bfUT+syRTiSgH5hWZJmNzY=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libsmdev";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libsmrawPython = python3Packages.buildPythonPackage rec {
    pname = "libsmraw-python";
    version = "20260902";
    pyproject = true;

    src = fetchPypi {
      pname = "libsmraw_python";
      inherit version;
      hash = "sha256-YAGyrRQQ5mcvqsktr0bRnMFCt87cdRN/SFU5Q5FqVKo=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libsmraw";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libvhdiPython = python3Packages.buildPythonPackage rec {
    pname = "libvhdi-python";
    version = "20260901";
    pyproject = true;

    src = fetchPypi {
      pname = "libvhdi_python";
      inherit version;
      hash = "sha256-EQbcOO4gCZltbuB/2Pr8TIUQZ9T3of5Ykom6Bke7Mfw=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libvhdi";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libvmdkPython = python3Packages.buildPythonPackage rec {
    pname = "libvmdk-python";
    version = "20260714";
    pyproject = true;

    src = fetchPypi {
      pname = "libvmdk_python";
      inherit version;
      hash = "sha256-1OurxT6PFMue+2fHM1fxNbFYanQKLB5B411D0ars4Y8=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libvmdk";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libvsapmPython = python3Packages.buildPythonPackage rec {
    pname = "libvsapm-python";
    version = "20260713";
    pyproject = true;

    src = fetchPypi {
      pname = "libvsapm_python";
      inherit version;
      hash = "sha256-MmsyFEGw/2xMnLphNF1pK7GDzn1/PPr/qqk31dOGSN0=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libvsapm";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libvsgptPython = python3Packages.buildPythonPackage rec {
    pname = "libvsgpt-python";
    version = "20260911";
    pyproject = true;

    src = fetchPypi {
      pname = "libvsgpt_python";
      inherit version;
      hash = "sha256-Us/dMSpY4jv8QXcfnSa6AZtfDRH6U8y3acP2Y/hm3oE=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libvsgpt";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libvshadowPython = python3Packages.buildPythonPackage rec {
    pname = "libvshadow-python";
    version = "20260714";
    pyproject = true;

    src = fetchPypi {
      pname = "libvshadow_python";
      inherit version;
      hash = "sha256-N4cFWAtVHMruFDLjLwCTQxoRRBRBl0hIylv+ehcUQG0=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libvshadow";
      license = lib.licenses.lgpl3Plus;
    };
  };

  libvslvmPython = python3Packages.buildPythonPackage rec {
    pname = "libvslvm-python";
    version = "20260901";
    pyproject = true;

    src = fetchPypi {
      pname = "libvslvm_python";
      inherit version;
      hash = "sha256-cr2XE6GFyt0jF16XEvJoOJvO4ZoTD/ZhFNPB3tWV2Jo=";
    };

    build-system = [ python3Packages.setuptools ];

    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for libvslvm";
      license = lib.licenses.lgpl3Plus;
    };
  };

  dfdatetime = python3Packages.buildPythonPackage rec {
    pname = "dfdatetime";
    version = "20261027";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-t8yurxyaCJOZeK79YuUOZ8rAnWcL70titF8stCaeEN0=";
    };

    meta = {
      description = "Digital Forensics Date and Time (dfDateTime)";
      license = lib.licenses.asl20;
    };
  };

  dtfabric = python3Packages.dtfabric;

  dfvfs = python3Packages.buildPythonPackage rec {
    pname = "dfvfs";
    version = "20260924";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-ixdJgC6Fq2RBVcITrAdO+edKdVVpKQVyHhNXt7mAzq4=";
    };

    dependencies = with python3Packages; [
      pyyaml
      xattr
      dfdatetime
      dtfabric
    ] ++ [
      pytsk3
      libregfPython
      libbdePython
      libcaesPython
      libcregPython
      libesedbPython
      libevtPython
      libevtxPython
      libewfPython
      libfcryptoPython
      libfsapfsPython
      libfsextPython
      libfsfatPython
      libfshfsPython
      libfsntfsPython
      libfsxfsPython
      libfvdePython
      libfwntPython
      libfwsiPython
      liblnkPython
      libluksdePython
      libmodiPython
      libmsiecfPython
      libolecfPython
      libphdiPython
      libqcowPython
      libsccaPython
      libsigscanPython
      libsmdevPython
      libsmrawPython
      libvhdiPython
      libvmdkPython
      libvsapmPython
      libvsgptPython
      libvshadowPython
      libvslvmPython
    ];

    meta = {
      description = "Digital Forensics Virtual File System (dfVFS)";
      license = lib.licenses.asl20;
    };
  };

  pytsk3 = python3Packages.buildPythonPackage rec {
    pname = "pytsk3";
    version = "20260715";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-UIJfl8tbm98xGUZhBNeOm+9RLdCgzhYVrqcArS9Fe44=";
    };

    buildInputs = [ sleuthkit ];
    nativeBuildInputs = [
      pkg-config
      autoconf
      automake
      libtool
    ];

    meta = {
      description = "Python bindings for The Sleuth Kit (TSK)";
      license = lib.licenses.asl20;
    };
  };

  dfwinreg = python3Packages.buildPythonPackage rec {
    pname = "dfwinreg";
    version = "20260411";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-QHK1MyiKedhkgdDdtPrBBGGmdUN+eK0rV0Y7T3SOf+g=";
    };

    dependencies = [
      dfdatetime
      dtfabric
      libcregPython
      libregfPython
    ];

    meta = {
      description = "Digital Forensics Windows Registry (dfWinReg)";
      license = lib.licenses.asl20;
    };
  };

  acstore = python3Packages.buildPythonPackage rec {
    pname = "acstore";
    version = "20260411";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-+1kpSulAxp4+BFwLMicL9wUQU2x6/JDF9VIeKzgrTI4=";
    };

    dependencies = with python3Packages; [
      pyyaml
      protobuf
    ];

    meta = {
      description = "Attribute Container Storage (ACStore)";
      license = lib.licenses.asl20;
    };
  };

  artifacts = python3Packages.buildPythonPackage rec {
    pname = "artifacts";
    version = "20260421";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-nCfWaM4nCwjiWR5n94mleDVvX2nHNH2B4PbkwSGzyfE=";
    };

    dependencies = with python3Packages; [ pyyaml ];

    meta = {
      description = "ForensicArtifacts artifacts definition repository (python bindings)";
      license = lib.licenses.asl20;
    };
  };

  flor = python3Packages.buildPythonPackage rec {
    pname = "flor";
    version = "1.1.3";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchurl {
      url = "https://files.pythonhosted.org/packages/d7/bc/cf69186c4c88de6e2f87a1d1ccb619b5f91184453625c0a77ad77c68f402/Flor-1.1.3.tar.gz";
      hash = "sha256-H6wQHhYURtuy7lN51blQuwFf5tkFaDhaVJtTjKEv6UI=";
    };

    meta = {
      description = "Fully-Ordered oRdered dIctionary (flor)";
      license = lib.licenses.mit;
    };
  };

  dfimagetools = python3Packages.buildPythonPackage rec {
    pname = "dfimagetools";
    version = "20260507";
    pyproject = true;

    build-system = with python3Packages; [ setuptools ];

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-emvV9Wosiaf7ytqy6teCIlVFM8thbhGm+NmhEzvhwHg=";
    };

    dependencies = with python3Packages; [
      pyyaml
      xattr
      artifacts
      dfdatetime
      dfvfs
      dfwinreg
      dtfabric
    ] ++ [
      libregfPython
      libbdePython
      libcaesPython
      libcregPython
      libesedbPython
      libevtPython
      libevtxPython
      libewfPython
      libfcryptoPython
      libfsapfsPython
      libfsextPython
      libfsfatPython
      libfshfsPython
      libfsntfsPython
      libfsxfsPython
      libfvdePython
      libfwntPython
      libfwsiPython
      liblnkPython
      libluksdePython
      libmodiPython
      libmsiecfPython
      libolecfPython
      libphdiPython
      libqcowPython
      libsccaPython
      libsigscanPython
      libsmdevPython
      libsmrawPython
      libvhdiPython
      libvmdkPython
      libvsapmPython
      libvsgptPython
      libvshadowPython
      libvslvmPython
    ];

    meta = {
      description = "Digital Forensics Image Tools (dfImageTools)";
      license = lib.licenses.asl20;
    };
  };

in
python3Packages.buildPythonApplication rec {
  pname = "plaso";
  version = "20261027";
  pyproject = true;

  src = fetchPypi {
    inherit pname version;
    hash = "sha256-r6OfgLNPPWJoZrESkm/xojZJMoHRASBz8P4dYsrxky8=";
  };

  build-system = with python3Packages; [
    setuptools
    wheel
  ];

  dependencies = with python3Packages; [
    pyyaml
    xlsxwriter
    bencode-py
    certifi
    defusedxml
    lz4
    opensearch-py
    pefile
    psutil
    pyparsing
    python-dateutil
    pytz
    pyzmq
    redis
    requests
    xattr
    yara-python
    zstd
  ] ++ [
    acstore
    artifacts
    dfdatetime
    dfvfs
    dfimagetools
    dfwinreg
    dtfabric
    flor
    pytsk3
  ] ++ [
    libregfPython
      libbdePython
      libcaesPython
      libcregPython
      libesedbPython
      libevtPython
      libevtxPython
      libewfPython
      libfcryptoPython
      libfsapfsPython
      libfsextPython
      libfsfatPython
      libfshfsPython
      libfsntfsPython
      libfsxfsPython
      libfvdePython
      libfwntPython
      libfwsiPython
      liblnkPython
      libluksdePython
      libmodiPython
      libmsiecfPython
      libolecfPython
      libphdiPython
      libqcowPython
      libsccaPython
      libsigscanPython
      libsmdevPython
      libsmrawPython
      libvhdiPython
      libvmdkPython
      libvsapmPython
      libvsgptPython
      libvshadowPython
      libvslvmPython
  ];

  doCheck = false;

  meta = {
    description = "Plaso (log2timeline) - Super timeline all the things";
    license = lib.licenses.asl20;
    mainProgram = "log2timeline";
  };
}
