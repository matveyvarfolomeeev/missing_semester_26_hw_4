resource "yandex_vpc_subnet" "alb" {
  name           = "hw4-alb"
  network_id     = yandex_vpc_network.lab.id
  zone           = var.zone
  v4_cidr_blocks = ["10.44.1.0/24"]
}

resource "yandex_vpc_security_group" "alb" {
  name       = "hw4-alb"
  network_id = yandex_vpc_network.lab.id

  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    protocol          = "TCP"
    port              = 30080
    predefined_target = "loadbalancer_healthchecks"
  }
  egress {
    protocol       = "TCP"
    port           = 8080
    v4_cidr_blocks = yandex_vpc_subnet.vm.v4_cidr_blocks
  }
}

resource "yandex_alb_target_group" "web" {
  name = "hw4-web"
  dynamic "target" {
    for_each = ["web-1", "web-2"]
    content {
      subnet_id  = yandex_vpc_subnet.vm.id
      ip_address = yandex_compute_instance.vm[target.value].network_interface[0].ip_address
    }
  }
}

resource "yandex_alb_backend_group" "web" {
  name = "hw4-web"
  http_backend {
    name             = "hw4-http"
    port             = 8080
    weight           = 1
    target_group_ids = [yandex_alb_target_group.web.id]
    load_balancing_config {
      mode            = "ROUND_ROBIN"
      panic_threshold = 0
    }
    healthcheck {
      interval            = "3s"
      timeout             = "1s"
      healthy_threshold   = 2
      unhealthy_threshold = 2
      http_healthcheck {
        path = "/"
      }
    }
  }
}

resource "yandex_alb_http_router" "web" {
  name = "hw4-router"
}

resource "yandex_alb_virtual_host" "web" {
  name           = "hw4-host"
  http_router_id = yandex_alb_http_router.web.id
  route {
    name = "hw4-http"
    http_route {
      http_route_action {
        backend_group_id = yandex_alb_backend_group.web.id
      }
    }
  }
}

resource "yandex_alb_load_balancer" "web" {
  name               = "hw4-alb"
  network_id         = yandex_vpc_network.lab.id
  security_group_ids = [yandex_vpc_security_group.alb.id]
  depends_on         = [yandex_alb_virtual_host.web]

  allocation_policy {
    location {
      zone_id   = var.zone
      subnet_id = yandex_vpc_subnet.alb.id
    }
  }
  listener {
    name = "http"
    endpoint {
      address {
        external_ipv4_address {}
      }
      ports = [80]
    }
    http {
      handler {
        http_router_id = yandex_alb_http_router.web.id
      }
    }
  }
}

output "alb" {
  value = yandex_alb_load_balancer.web.listener[0].endpoint[0].address[0].external_ipv4_address[0].address
}
