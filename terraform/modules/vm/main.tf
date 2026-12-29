# Module vm : image Ubuntu (source de données), IP publique statique et instance Compute Engine.
#
# À compléter : déplacer ici la source de données google_compute_image,
# l'adresse IP statique (pip) et l'instance (vm) de la séance 2,
# en gardant les mêmes noms de ressources (pip, vm) et les mêmes noms dans GCP.
# Le module reçoit le contenu de la clé publique (ssh_public_key), pas son chemin :
# il ne lit aucun fichier du poste qui l'appelle.
#
# Dans metadata :
#   ssh-keys = "${var.admin_username}:${trimspace(var.ssh_public_key)}"

data "google_compute_image" "ubuntu" {
  family  = "ubuntu-2404-lts-amd64"
  project = "ubuntu-os-cloud"
}

resource "google_compute_address" "pip" {
  name   = "pip-${var.prefix}"
  region = var.region
}

resource "google_compute_instance" "vm" {
  # checkov:skip=CKV_GCP_40:IP publique voulue pour SSH et tunnel Streamlit, protegee par pare-feu
  # checkov:skip=CKV_GCP_38:chiffrement par defaut Google suffisant pour ce TP, CSEK non necessaire
  name         = "vam-${var.prefix}"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = [var.ssh_tag]
  labels       = var.labels

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu.self_link
    }
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  network_interface {
    subnetwork = var.subnet_id
    access_config {
      nat_ip = google_compute_address.pip.address
    }
  }

  metadata = {
    block-project-ssh-keys = "true"
    ssh-keys               = "${var.admin_username}:${trimspace(var.ssh_public_key)}"
  }

  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image]
  }
}