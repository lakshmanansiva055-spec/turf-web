provider "aws" {
  region = "ap-south-1"
}

resource "aws_s3_bucket" "website_bucket" {
  bucket = "siva-truf-booking-bucket" # Change to your unique bucket name
}

resource "aws_s3_bucket_website_configuration" "website" {
  bucket = aws_s3_bucket.website_bucket.id

  index_document {
    suffix = "index.html"
  }

  error_document {
    key = "404.html"
  }
}

resource "aws_s3_bucket_public_access_block" "public_access" {
  bucket                  = aws_s3_bucket.website_bucket.id
  block_public_acls       = false
  ignore_public_acls      = false
  block_public_policy     = false
  restrict_public_buckets = false
}

data "aws_iam_policy_document" "website_policy" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.website_bucket.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    effect = "Allow"
  }
}

resource "aws_s3_bucket_policy" "website_bucket_policy" {
  bucket = aws_s3_bucket.website_bucket.id
  policy = data.aws_iam_policy_document.website_policy.json
}

# Upload all HTML and CSS files from site/ folder
resource "aws_s3_object" "website_files" {
  for_each = fileset("${path.module}/site", "*.*")

  bucket       = aws_s3_bucket.website_bucket.id
  key          = each.value
  source       = "${path.module}/site/${each.value}"
  
  content_type = lookup(
    {
      html = "text/html"
      css  = "text/css"
    },
    lower(regex("\\.([a-zA-Z]+)$", each.value)[0]),
    "application/octet-stream"
  )
  
  # Remove acl line - not needed because bucket policy handles public access
}

resource "aws_security_group" "web_sg" {
  name        = "allow_http_ssh_terraform_vg2"
  description = "Allow inbound HTTP and SSH traffic"

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "web_server" {
  ami                         = "ami-0dee22c13ea7a9a67" # Amazon Linux 2 in ap-south-1
  instance_type               = "t2.micro"
  key_name                    = "truf-booking-key" # Replace with your key pair name
  vpc_security_group_ids      = [aws_security_group.web_sg.id]
  associate_public_ip_address = true

  user_data = <<-EOF
    #!/bin/bash
    yum update -y
    yum install -y httpd aws-cli
    systemctl enable httpd
    systemctl start httpd
    aws s3 sync s3://siva-truf-booking-bucket /var/www/html --region ap-south-1
  EOF

  tags = {
    Name = "TrufBookingWebServer"
  }

  depends_on = [aws_s3_object.website_files]
}

output "s3_website_url" {
  value = aws_s3_bucket_website_configuration.website.website_endpoint
}

output "ec2_public_ip" {
  value = aws_instance.web_server.public_ip
}

