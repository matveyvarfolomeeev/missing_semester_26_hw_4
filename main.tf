variable "zone" {
  default = "ru-central1-a"
}

variable "ssh_key" {
  type = string
}

data "yandex_compute_image" "debian" {
  folder_id = "standard-images"
  family    = "debian-12"
}

resource "yandex_vpc_network" "lab" {
  name = "hw4-net"
}

resource "yandex_vpc_subnet" "vm" {
  name           = "hw4-vm"
  network_id     = yandex_vpc_network.lab.id
  zone           = var.zone
  v4_cidr_blocks = ["10.44.0.0/24"]
}

resource "yandex_vpc_security_group" "jump" {
  name       = "hw4-jump"
  network_id = yandex_vpc_network.lab.id

  ingress {
    description    = "Key-only SSH from Cloud Shell (rotating source addresses)"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    description    = "SSH and direct HTTP denial test"
    protocol       = "TCP"
    from_port      = 1
    to_port        = 65535
    v4_cidr_blocks = yandex_vpc_subnet.vm.v4_cidr_blocks
  }
}

resource "yandex_vpc_security_group" "web" {
  name       = "hw4-web"
  network_id = yandex_vpc_network.lab.id

  ingress {
    description       = "SSH via jump host"
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.jump.id
  }
  ingress {
    description       = "HTTP and health checks from ALB only"
    protocol          = "TCP"
    port              = 8080
    security_group_id = yandex_vpc_security_group.alb.id
  }
}

resource "yandex_compute_instance" "vm" {
  for_each    = { jump = 10, web-1 = 11, web-2 = 12 }
  name        = "hw4-${each.key}"
  hostname    = "hw4-${each.key}"
  zone        = var.zone
  platform_id = "standard-v3"
  resources {
    cores         = 2
    core_fraction = 20
    memory        = 1
  }
  boot_disk {
    auto_delete = true
    initialize_params {
      image_id = data.yandex_compute_image.debian.id
      type     = each.key == "web-2" ? "network-ssd" : "network-hdd"
      size     = 10
    }
  }
  network_interface {
    subnet_id          = yandex_vpc_subnet.vm.id
    ip_address         = cidrhost(one(yandex_vpc_subnet.vm.v4_cidr_blocks), each.value)
    nat                = each.key == "jump"
    security_group_ids = [each.key == "jump" ? yandex_vpc_security_group.jump.id : yandex_vpc_security_group.web.id]
  }
  metadata = {
    user-data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
      ssh_key = var.ssh_key
      web     = each.key != "jump"
    })
  }
}

output "jump" {
  value = yandex_compute_instance.vm["jump"].network_interface[0].nat_ip_address
}
