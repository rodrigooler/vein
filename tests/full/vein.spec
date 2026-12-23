# Uses every feature. check.sh generates everything else in this directory and tests it.
resource customer customers auth
  name       str        required filter
  email      str        required unique max=254
  born_on    date       filter

resource order orders auth
  customer_id  ref(customer)              required filter
  status       enum(open,paid,cancelled)  required filter
  source       enum(web,store)            filter
  total_cents  money                      required filter min=1
  gift         bool                       required filter
  quantity     int                        filter min=1 max=99
  due_on       date                       required filter
  sent_at      timestamp                  required filter
  seen_at      timestamp                  filter
  note         str                        filter max=500
  stage        enum(new,packed,sent)      filter start=new
  urgent       bool                       start=false
  calls        int                        start=0 min=0 max=5
  tip_cents    money                      start=0
  action pack stage from=new to=packed
  action send stage from=new,packed to=sent
    carrier    enum(air,sea)              required
    weight     int                        required min=1 max=50
    cost_cents money
    left_on    date                       required
    left_at    timestamp
    comment    str                        max=20
    buyer_id   ref(customer)              required
  action call
  limit 20 per customer_id where status=open
  check seen_at >= sent_at
  check total_cents <= 1000000

resource booking bookings auth
  customer_id  ref(customer)              required
  starts_on    date                       required
  ends_on      date                       required
  adults       int                        required min=1
  beds         int                        required
  children     int
  held         bool                       required
  check ends_on > starts_on
  check beds >= adults
  check children < beds
  limit 10 per customer_id
  freeze held=true
