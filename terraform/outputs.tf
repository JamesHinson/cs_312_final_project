output "instance_public_ip" {
  description = "Elastic IP address of the Minecraft server"
  value       = aws_eip.minecraft.public_ip
}

output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.minecraft.id
}

output "minecraft_connect_address" {
  description = "Address players use to connect to the server"
  value       = "${aws_eip.minecraft.public_ip}:25565"
}

output "nmap_command" {
  description = "nmap command to verify the server is running"
  value       = "nmap -sV -Pn -p T:25565 ${aws_eip.minecraft.public_ip}"
}
