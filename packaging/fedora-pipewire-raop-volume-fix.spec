Name:           fedora-pipewire-raop-volume-fix
Version:        1.4.0
Release:        1%{?dist}
Summary:        Disable PipeWire RAOP/AirPlay discovery to prevent speakers jumping to 100%% volume

License:        MIT
URL:            https://github.com/hoak2/fedora-pipewire-raop-volume-fix
Source0:        %{name}-%{version}.tar.gz

BuildArch:      noarch
Requires:       pipewire

%description
Workaround for the Fedora PipeWire RAOP/AirPlay issue where network speakers
(e.g. Sonos, WiiM, HomePods) jump to 100% volume on shutdown or session
teardown. This package disables the default RAOP discovery via a PipeWire
config drop-in and installs the raop-fix CLI plus diagnostics command.

%prep
%autosetup -n %{name}-%{version}

%build
# nothing to build

%install
install -Dm644 packaging/90-raop-fix.conf %{buildroot}%{_sysconfdir}/pipewire/pipewire.conf.d/90-raop-fix.conf
install -Dm755 install.sh %{buildroot}%{_bindir}/raop-fix
install -Dm755 diagnose.sh %{buildroot}%{_bindir}/raop-fix-diagnose

%files
%license LICENSE
%doc README.md
%config(noreplace) %{_sysconfdir}/pipewire/pipewire.conf.d/90-raop-fix.conf
%{_bindir}/raop-fix
%{_bindir}/raop-fix-diagnose

%changelog

* Sat Dec 26 2026 hoak2 <hoak2@users.noreply.github.com> - 1.4.0-1
- Release 1.4.0
* Sat Dec 26 2026 hoak2 <hoak2@users.noreply.github.com> - 1.3.0-1
- Preserve default sink mute/volume across PipeWire restart (e.g. Bluetooth headset)
- Initial RPM package packaging updated

* Sat Dec 26 2026 hoak2 <hoak2@users.noreply.github.com> - 1.2.0-1
- Initial RPM package
