output "tables" {
  description = "By key: the table name, its DCR input stream (Custom-<table>) and its columns."
  value = {
    for key, name in var.table_names : key => {
      name    = name
      stream  = "Custom-${name}"
      columns = local.columns[key]
    }
  }
}
