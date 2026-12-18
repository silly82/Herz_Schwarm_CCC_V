Name: harbour-herz
Version: 0.1.4
Release: 1
Summary: Herz-Schwarm BLE Companion
License: MIT
URL: https://github.com/silly82/Herz_Schwarm_CCC_V
Group: Applications/Communications
Source0: %{name}-%{version}.tar.bz2
BuildRequires: pkgconfig(sailfishapp)
BuildRequires: pkgconfig(Qt5Quick)
BuildRequires: pkgconfig(Qt5DBus)
Requires: sailfishsilica-qt5
Requires: bluez5

%description
Native Sailfish OS companion for one Herz-Schwarm LED badge.

%prep
%setup -q -n %{name}-%{version}

%build
%qmake5
%make_build

%install
%qmake5_install

%files
%{_bindir}/%{name}
%{_datadir}/applications/%{name}.desktop
%{_datadir}/%{name}/qml
%{_datadir}/icons/hicolor/scalable/apps/%{name}.svg

%changelog
* Fri Dec 18 2026 Herz Companion <herz@example.invalid> - 0.1.4-1
- Validate BLE responses and explain timeouts and rejected commands.

* Fri Dec 18 2026 Herz Companion <herz@example.invalid> - 0.1.3-1
- Request encryption through the protected session read.

* Fri Dec 18 2026 Herz Companion <herz@example.invalid> - 0.1.2-1
- Collect BLE scan results and connect before pairing.

* Fri Dec 18 2026 Herz Companion <herz@example.invalid> - 0.1.0-1
- First Sailfish OS Companion test build.
