# Jellyfin docker setup

Welcome to the docker setup for a classic jellyfin setup. This repository contains my own docker compose, scripts and other files usefull to setup a jellyfin media server.

## Table of Contents
- [Introduction](#introduction)
- [Prerequisites](#prerequisites)
- [VPN](#vpn)
- [Configuration of the containers](#configuration-of-the-containers)
    - [Qbittorrent](#qbittorrent)
    - [Prowlarr](#prowlarr)
    - [Radarr](#radarr)
    - [Sonarr](#sonarr)
    - [Jellyfin](#jellyfin)
    - [Jellyseerr](#jellyseerr)
    - [Bazarr (optional)](#bazarr-optional)
    - [Tdarr & Navidrome (optional)](#tdarr--navidrome-optional)
- [Usage](#usage)

## Introduction
This repository contains a docker-compose file that sets up a jellyfin media server along with several supporting services such as:

### Services included
***Gluetun***

Gluetun is a VPN client container that allows up to connect to VPN servers. Supports ProtonVPN which supports port forwarding. We need this to have a torrent client working properly.

***Qbittorrent***

Qbittorrent is a torrent client that will be connected to the VPN via gluetun. Torrents will be downloaded securely through the VPN.

***Flaresolverr***

Flaresolverr is a cloudflare bypass service that will allow torrent sites to be accessed without issues. No setup is required, it works out of the box.

***Prowlarr***

Prowlarr is an indexer manager that will manage all the indexers for Sonarr and Radarr. Indexers are sources where Sonarr and Radarr will search for media to download.

***Sonarr***

Sonarr is a TV show management service that will automatically download and manage TV shows.
Sonarr will also move the downloaded files to the appropriate folders in Jellyfin.

***Radarr***

Radarr is a movie management service that will automatically download and manage movies.
Radarr will also move the downloaded files to the appropriate folders in Jellyfin.

***Jellyseerr***

Jellyseerr is a media request management service that allows users to request media to be added to the jellyfin server. It integrates with Sonarr and Radarr to automate the process.

***Jellyfin***

Jellyfin is the main media server that will host and stream the media content.


### Optional Services

#### Bazarr
Bazarr is a subtitle management service that will automatically download and manage subtitles for the media content.

#### Tdarr
Tdarr is a media transcoding and management service that will automatically transcode media files to optimize storage and playback.

#### Navidrome
Navidrome is a music server that will host and stream music content.

## Prerequisites
This setup doesn't require a beast machine, a simple old laptop or a small server will do the job. NVIDIA GPU or Intel QuickSync is recommended for hardware transcoding support in Jellyfin.

First, start by making sure your system is up to date:
```bash
sudo apt update && sudo apt upgrade -y
```

Next, install [Docker](https://docs.docker.com/engine/install/ubuntu/) and Docker Compose if you haven't already:
```bash
sudo apt-get update
sudo apt-get install ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
  $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" | \
  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update

sudo apt-get install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# To enable non-root user to run docker commands
sudo groupadd docker
sudo usermod -aG docker $USER
newgrp docker
# You may need to log out and log back in for this to take effect or restart your system.
```

If you plan to use hardware transcoding with an NVIDIA GPU, install the [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html#installation) (You need to have the NVIDIA drivers installed first):
```bash
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg \
  && curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
    sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
    sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

sudo sed -i -e '/experimental/ s/^#//g' /etc/apt/sources.list.d/nvidia-container-toolkit.list
sudo apt-get update
export NVIDIA_CONTAINER_TOOLKIT_VERSION=1.17.8-1
  sudo apt-get install -y \
      nvidia-container-toolkit=${NVIDIA_CONTAINER_TOOLKIT_VERSION} \
      nvidia-container-toolkit-base=${NVIDIA_CONTAINER_TOOLKIT_VERSION} \
      libnvidia-container-tools=${NVIDIA_CONTAINER_TOOLKIT_VERSION} \
      libnvidia-container1=${NVIDIA_CONTAINER_TOOLKIT_VERSION}

sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker

# For rootless usage, run:
nvidia-ctk runtime configure --runtime=docker --config=$HOME/.config/docker/daemon.json
systemctl --user restart docker
sudo nvidia-ctk config --set nvidia-container-cli.no-cgroups --in-place
```

## VPN
This setup uses Gluetun with ProtonVPN. If you have a different VPN provider, you may need to adjust the configuration accordingly (look at [Gluetun's documentation](https://github.com/qdm12/gluetun/tree/master/internal/provider))

Go to [ProtonVPN's](https://account.protonvpn.com/downloads) website, scroll down to "Wireguad configuration"
- set a name for the configuration
- select your desired server, linux in our case
- enable port forwarding
- click on "Create"
- download the configuration file (we're gonna need it)
![](screenshots/gluetun1.png)

Now open the environment file `.env` and fill in the Wireguard configuration values from the downloaded file:
- WIREGUARD_PUBLIC_KEY
- WIREGUARD_PRIVATE_KEY
- WIREGUARD_ADDRESSES
- VPN_ENDPOINT_IP
- VPN_ENDPOINT_PORT
- VPN_DNS_ADDRESS
- GATEWAY_IP (for script usage)

## Configuration of the containers
We will now configure each of the services to work together. Open the `.env` file and adjust the following variables as needed:
- PUID and PGID: Set these to the user and group IDs that you want the containers to run as. This is important for file permissions.
- TZ: Set this to your local timezone.

You can remove the bazarr, tdarr and navidrome services from the `docker-compose.yml` file if you don't plan to use them.

#### Media folders
Make sure you make a directory for downloads and media folders that will be used by the services. You can adjust the paths in the `docker-compose.yml` and `.env` file if needed (my folders are `/mnt/ext_1/media/`, `/mnt/ext_1/media_downloads/` and `/mnt/ext_2/media/`). I don't recommend changing the folder path inside the containers (e.g. `/downloads`, `/sonarr`, `/radarr`), only change the host paths.

#### Starting the containers
Before being able to configure the services, you need to start the containers :
```bash
docker compose up -d
```

### Qbittorrent
The qbittorrent container UI is accessible at `http://<your-server-ip>:8080`. The default username is `admin` and the password can be found by looking at the logs of the qbittorrent container:
```bash
docker logs qbittorrent
```
Once logged in, we're gonna set new credentials. Go in the settings (the gear icon), then in the "Web UI" tab. Change the username and password to your desired values (⚠️make sure to update the `.env` file accordingly⚠️).

![](screenshots/qbit5.png)

Now we're gonna create categories for Sonarr and Radarr. Go to the left sidebar, then right click on "Categories" and select "Add category". Create two categories named `sonarr` and `radarr`. Set the save path to `/downloads/sonarr` and `/downloads/radarr` respectively.

![](screenshots/qbit1.png)
![](screenshots/qbit3.png)

Finally, we need to setup some final things in the settings. Go to the "Downloads" tab and set the "Saving Management" so that it looks like this:
![](screenshots/qbit2.png)

Also, you make it so that the completed downloads are removed from the download directory after a certain time. You can do this in the "BitTorrent" tab and setting the seeding limit like this:
![](screenshots/qbit4.png)

The Script in the `scripts` folder will take care of updating automaticaly the port used by protonvpn for port forwarding in qbittorrent.

### Prowlarr
The Prowlarr container UI is accessible at `http://<your-server-ip>:9696`.
You will be greeted by the auth setup page. Fill it out as you wish, here is my setup:
![](screenshots/prowlarr0.png)

First we will add the flaresolver indexer proxy. Got to "Settings" > "Indexers" tab. Click on the "+" button, select "FlareSolverr" and click on "Save".
![](screenshots/prowlar2.png)

Now we're gonna add some indexers. Go to the "Indexers" tab and click on the "+" button. You can sort them by language and privacy (Non-public indexers will need you to have an account). Select an indexer and make sure to test it before saving it (you rarely need extra configuration). I recommend adding a couple of indexers to have a good variety of sources.
![](screenshots/prowlar5.png)

Later once Sonarr and Radarr are setup, we will need to add them as apps in Prowlarr. You will just need to provide the API key from each app (in Sonarr/Radarr go to "Settings" > "General" tab to find it) and click on "Test" and "Save".
![](screenshots/prowlar3.png)

### Radarr
The Radarr container UI is accessible at `http://<your-server-ip>:7878`.
Go to "Settings" > "Media Management" tab. Add a new root folder to each of your desired media folders (`/radarr` in my case).
![](screenshots/radarr1.png)

Now go to the Profiles tab and create/delete profiles as you wish. They will be used to set the quality of the downloads when requesting media.
![](screenshots/radarr3.png)
![](screenshots/radarr2.png)

You will also need to setup the download client. Go to "Settings" > "Download Clients" tab. Click on the "+" button and select "qBittorrent". You will only need to fill the username and password you used to login into qbittorrent earlier. Set the category to `radarr` and click on "Test" and "Save".
![](screenshots/radarr5.png)

Finally, don't forget to add Radarr as an app in Prowlarr as explained earlier.

### Sonarr
The Sonarr container UI is accessible at `http://<your-server-ip>:8989`.
Setup is the same as Radarr, except for how the profiles work. 

If, like me, you want to have a different profile for each language, you will need to create custom profiles. Go to the "Custom Formats" tab and click on "+", give it a name and add a condition (language in our case). Select the desired language and enable `Required`. Save everything and go to the Profiles tab. Create a new profile or edit an existing one and change the point value for each custom format accordingly. The scoring system will then pick the best match based on your custom formats and which torrent has the most points.
![](screenshots/sonarr6.png)
![](screenshots/sonarr5.png)
![](screenshots/sonarr3.png)

Finally, don't forget to add Sonarr as an app in Prowlarr as explained earlier.

### Jellyfin
The Jellyfin container UI is accessible at `http://<your-server-ip>:8096`.

You will be greeted by the initial setup wizard. Follow the steps to create your admin account and set up your media libraries. When adding media libraries, make sure to point them to the correct folders where Sonarr and Radarr will place the downloaded media (`/sonarr` and `/radarr` respectively). You can have multiple folder for each library if needed. Also, do not enable automatic port mapping. The setup should be easy.
![](screenshots/jellyfin3.png)

To enable hardware transcoding, go to "Dashboard" > "Playback" tab and enable the hardware acceleration option that matches your setup (NVIDIA or Intel QuickSync). Setup will vary depending on your hardware. Refer to the [Jellyfin documentation](https://jellyfin.org/docs/general/post-install/transcoding/hardware-acceleration/) for more details.

### Jellyseerr
The Jellyseerr container UI is accessible at `http://<your-server-ip>:5055`.
You will be greeted by a setup wizard.
First, select Jellyfin as your media server and provide the necessary details (email, jellyfin username and password). Then Sync your libraries and enable each of them. After that, you will need to connect your Sonarr and Radarr instances. For each: give it a name, provide the API key and click on "Test", then choose a default profile and root folder and click on "Save".
![](screenshots/jellyseerr2.png)
![](screenshots/jellyseerr4.png)
![](screenshots/jellyseerr5.png)

### Bazarr (optional)
The Bazarr container UI is accessible at `http://<your-server-ip>:6767`.

- Add languages for subtitles in the "Languages" tab.
- Create a profile and add the languages to them.
- Configure different subtitle providers in the "Providers" tab.
- If you want to, you can enable automatic subtitle audio sync (will prevent subtitles from being out of sync) in the "Settings" > "Subtitles" tab.
- Finally, link Bazarr to Sonarr and Radarr in the "Settings" > "Sonarr/Radarr" tab by providing the API keys and testing the connections.

![](screenshots/bazarr1.png)
![](screenshots/bazarr2.png)
![](screenshots/bazarr3.png)
![](screenshots/bazarr4.png)
![](screenshots/bazarr5.png)

### Tdarr & Navidrome (optional)
Navidrome is easy to setup, UI is accessible at `http://<your-server-ip>:4533`.

Tdarr UI is accessible at `http://<your-server-ip>:8265`. Setup is guided by a wizard.

## Usage
To start the containers, run:
```bash
docker compose up -d
```
To stop the containers, run:
```bash
docker compose down
```
To view the logs of a specific container, run:
```bash
docker logs <container_name>
```

