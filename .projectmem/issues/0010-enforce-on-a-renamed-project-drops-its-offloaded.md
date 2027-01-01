# #0010 enforce on a renamed project drops its offloaded dependencies and links an empty directory instead

- 2027-01-01T10:57:15Z `issue`: enforce on a renamed project drops its offloaded dependencies and links an empty directory instead [bin/nodetmp link_directory]
- 2027-01-01T11:09:04Z `fix`: link_directory moves the old store of a renamed project to its new store; a copied project still starts empty
