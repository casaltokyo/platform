Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc, /\Acode\z/, /\Aannouncement_request\z/,
  :allerg, :attendee, :birth, :child, :contact, /\Acorrection\z/, :famil, :phone, :photo_refusal, :photo_sender, /\Aname\z/, /\Aperson\z/, /\Aquery\z/,
  /\Ablocks\z/, /\Aclass_request\z/, /\Aexpense\z/, /\Areason\z/, /\Areceipt\z/, /\Arecord\z/, /\Atitle\z/,
  /\Abudget_line\z/, /\Aguest_notice\z/, /\Amail_text\z/, /\Amanual\z/, /\Amanual_source\z/, /\Amanual_task\z/, /\Amessage\z/, /\Aother_income\z/, /\Arecap\z/, /\Ashopping_item\z/, /\Astop\z/, /\Asupplier\z/, /\Atask\z/, /\Aticket_code\z/
]
