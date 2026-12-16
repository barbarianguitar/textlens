program fortran_comment_quotes
  implicit none
  character(len=40) :: text
  integer :: x

  ! don't let a commented contraction open a string
  ! it's a comment with an apostrophe
  text = 'hello!world'
  text = "it's inside a string"
  x = 42
  ! don't color this line as code 's
  if (x > 0) then
    print *, 'ok''still string'
  end if
end program fortran_comment_quotes
