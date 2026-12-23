# A shop with real rules: rules/ is hand-written and kept here. check.sh generates the rest and tests it.
roles clerk manager

resource product products read=any write=manager
  name         str            required
  price_cents  money          required
  stock        int            start=0 min=0
  action restock roles=manager
    amount     int            required min=1 max=1000

resource customer customers read=any write=any
  name         str            required

resource order orders owner read=any write=any
  customer_id  ref(customer)  required filter
  product_id   ref(product)   required
  quantity     int            required min=1 max=100
  total_cents  money          required computed min=1
  status       enum(open,paid,cancelled)  start=open filter
  action pay status from=open to=paid roles=clerk
  action cancel status from=open,paid to=cancelled roles=any
    reason     str            required max=200
  freeze status=paid,cancelled
  limit 3 per customer_id where status=open

resource event events owner read=any write=manager
  order_id     ref(order)     required filter
  text         str            required
