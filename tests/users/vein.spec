# Users, roles and owned rows. check.sh generates everything else in this directory and tests it.
roles clerk manager

resource product products read=any write=manager
  sku          str            required unique
  price_cents  money          required

resource customer customers owner read=any write=any
  email        str            required unique filter

resource order orders owner read=any create=clerk update=clerk,manager delete=manager
  customer_id  ref(customer)  required filter
  product_id   ref(product)   required
  gift_to      str
  referrer_id  ref(customer)
  due_on       date           filter
  status       enum(open,paid,shipped)  start=open
  action pay status from=open to=paid roles=clerk
  action reopen status from=paid,shipped to=open roles=any
    reason     str            required max=20
    old_id     ref(customer)
  action ping roles=manager
  freeze status=paid,shipped
  limit 15 per owner_id where status=open
  limit 12 per customer_id where status=paid

resource ticket tickets read=clerk write=clerk
  customer_id  ref(customer)  required
