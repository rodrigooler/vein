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
