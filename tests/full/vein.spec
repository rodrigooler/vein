# Uses every feature. check.sh generates everything else in this directory and tests it.
resource customer customers auth
  name       str        required
  email      str        required unique max=254
  born_on    date

resource order orders auth
  customer_id  ref(customer)              required
  status       enum(open,paid,cancelled)  required
  total_cents  money                      required min=1
  gift         bool                       required
  quantity     int                        min=1 max=99
  due_on       date                       required
  sent_at      timestamp                  required
  seen_at      timestamp
  note         str                        max=500
