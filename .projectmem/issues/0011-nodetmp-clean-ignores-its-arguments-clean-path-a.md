# #0011 nodetmp clean ignores its arguments: "clean PATH" and "clean --help" both clean the current project

- 2027-01-01T10:57:15Z `issue`: nodetmp clean ignores its arguments: "clean PATH" and "clean --help" both clean the current project [bin/nodetmp do_clean]
- 2027-01-01T11:09:04Z `fix`: clean and status accept a path, unknown options fail, and COMMAND --help only prints help
