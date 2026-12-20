# Задание 4: ресурсы сети перенесены из корневого модуля в modules/network.
# Блоки moved говорят Terraform, что это те же объекты: он переименует их в состоянии, а не пересоздаст.
moved {
  from = azurerm_virtual_network.this
  to   = module.network.azurerm_virtual_network.this
}

moved {
  from = azurerm_subnet.this
  to   = module.network.azurerm_subnet.this
}

moved {
  from = azurerm_network_security_group.this
  to   = module.network.azurerm_network_security_group.this
}

moved {
  from = azurerm_subnet_network_security_group_association.this
  to   = module.network.azurerm_subnet_network_security_group_association.this
}
