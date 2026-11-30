# Repack of the Canonical Dragonwing linux-firmware-dragonwing deb
# payload: the firmware blobs under /usr/lib/firmware/updates (the
# QCS8300 DSP set, the Adreno zap shader, video, Wi-Fi and Bluetooth
# blobs the stock Ubuntu kernel loads from the updates directory,
# which sits ahead of /usr/lib/firmware in it's search path). This
# is the fallback path for board firmware updates: the deb is the
# only channel Arduino's stock image gets firmware updates through,
# so the repack pipeline pulls the updated deb and republishes it
# as an RPM next to the Fedora qcom-firmware the image already
# carries. The build stages the extracted deb tree at
# %{_sourcedir}/payload before rpmbuild runs.
# Deb-Version: 20261023 (last hand-verified snapshot; the repack pipeline stamps the live value as a Provides at build time)
Name:           linux-firmware-dragonwing
Version:        20261023
Release:        1.azl
Summary:        Qualcomm Dragonwing firmware blobs from the Ubuntu Dragonwing feed
License:        LicenseRef-Qualcomm-Proprietary
BuildArch:      noarch

%description
Firmware blobs for Qualcomm Dragonwing IoT platforms (QCS8300
family, including the Arduino Ventuno Q's Monza board), repackaged
from the Ubuntu Dragonwing linux-firmware-dragonwing deb for Azure
Linux Desktop. The payload installs to /usr/lib/firmware/updates,
the same path the deb uses, and does not replace any file the
Fedora qcom-firmware package owns under /usr/lib/firmware. The
blobs are Qualcomm proprietary; the deb's copyright file is
installed as the license text, the same terms the stock image
ships them under.

%prep
test -d %{_sourcedir}/payload/usr/lib/firmware/updates/qcom/qcs8300
test -f %{_sourcedir}/payload/usr/share/doc/linux-firmware-dragonwing/copyright

%build

%install
P=%{_sourcedir}/payload
mkdir -p %{buildroot}/usr/lib/firmware
cp -a "$P"/usr/lib/firmware/updates %{buildroot}/usr/lib/firmware/updates
install -Dpm 0644 "$P"/usr/share/doc/linux-firmware-dragonwing/copyright %{buildroot}%{_licensedir}/%{name}/copyright

%files
%license %{_licensedir}/%{name}/copyright
/usr/lib/firmware/updates/
